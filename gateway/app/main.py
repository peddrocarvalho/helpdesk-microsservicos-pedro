from contextlib import asynccontextmanager
from pathlib import Path

import httpx
from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse, Response

WEB = Path(__file__).resolve().parents[1] / "web"

SERVICOS = {
    "usuarios": "http://usuarios:8001",
    "inventario": "http://inventario:8002",
    "chamados": "http://chamados:8003",
}

METODOS = ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]
TAMANHO_MAXIMO_REQUISICAO = 64 * 1024

CSP_TELA = (
    "default-src 'self'; script-src 'self'; style-src 'self'; "
    "img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; "
    "base-uri 'none'; form-action 'self'"
)


class ProtecaoHTTPMiddleware:
    """Aplica cabeçalhos de segurança e limita o corpo a 64 KiB no Gateway."""

    def __init__(self, app, max_body_bytes: int = TAMANHO_MAXIMO_REQUISICAO):
        self.app = app
        self.max_body_bytes = max_body_bytes

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        headers_entrada = {
            chave.decode("latin-1").lower(): valor.decode("latin-1")
            for chave, valor in scope.get("headers", [])
        }

        tamanho_declarado = headers_entrada.get("content-length")
        if tamanho_declarado is not None:
            try:
                tamanho = int(tamanho_declarado)
            except (TypeError, ValueError):
                await self._responder_413(scope, send)
                return

            if tamanho < 0 or tamanho > self.max_body_bytes:
                await self._responder_413(scope, send)
                return

        # Faz buffering limitado para também proteger requisições sem Content-Length
        # (por exemplo, corpos enviados em chunks).
        corpo = bytearray()
        while True:
            mensagem = await receive()

            if mensagem["type"] == "http.disconnect":
                return

            if mensagem["type"] != "http.request":
                continue

            corpo.extend(mensagem.get("body", b""))
            if len(corpo) > self.max_body_bytes:
                await self._responder_413(scope, send)
                return

            if not mensagem.get("more_body", False):
                break

        corpo_enviado = False

        async def receber_corpo():
            nonlocal corpo_enviado
            if not corpo_enviado:
                corpo_enviado = True
                return {
                    "type": "http.request",
                    "body": bytes(corpo),
                    "more_body": False,
                }
            return await receive()

        async def enviar_com_seguranca(mensagem):
            if mensagem["type"] == "http.response.start":
                atuais = {
                    chave.lower(): (chave, valor)
                    for chave, valor in mensagem.get("headers", [])
                }

                seguranca = {
                    b"content-security-policy": CSP_TELA.encode("latin-1"),
                    b"x-content-type-options": b"nosniff",
                    b"x-frame-options": b"DENY",
                    b"referrer-policy": b"no-referrer",
                    b"permissions-policy": b"camera=(), microphone=(), geolocation=()",
                    b"cross-origin-opener-policy": b"same-origin",
                }

                if "authorization" in headers_entrada:
                    seguranca[b"cache-control"] = b"no-store"

                for chave, valor in seguranca.items():
                    atuais[chave] = (chave, valor)

                mensagem = {
                    **mensagem,
                    "headers": list(atuais.values()),
                }

            await send(mensagem)

        await self.app(scope, receber_corpo, enviar_com_seguranca)

    async def _responder_413(self, scope, send):
        resposta = JSONResponse(
            status_code=413,
            content={"detail": "Requisição grande demais."},
        )
        resposta.headers.update({
            "Content-Security-Policy": CSP_TELA,
            "X-Content-Type-Options": "nosniff",
            "X-Frame-Options": "DENY",
            "Referrer-Policy": "no-referrer",
            "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
            "Cross-Origin-Opener-Policy": "same-origin",
        })
        if any(
            chave.lower() == b"authorization"
            for chave, _ in scope.get("headers", [])
        ):
            resposta.headers["Cache-Control"] = "no-store"
        await resposta(scope, _receber_vazio, send)


async def _receber_vazio():
    return {"type": "http.request", "body": b"", "more_body": False}


@asynccontextmanager
async def ciclo_de_vida(app: FastAPI):
    app.state.cliente = httpx.AsyncClient(timeout=10.0)
    yield
    await app.state.cliente.aclose()


app = FastAPI(
    title="HelpDesk TI - API Gateway",
    version="1.0.0",
    lifespan=ciclo_de_vida,
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)

app.add_middleware(
    ProtecaoHTTPMiddleware,
    max_body_bytes=TAMANHO_MAXIMO_REQUISICAO,
)


@app.get("/", include_in_schema=False)
def inicio():
    return FileResponse(WEB / "index.html")


@app.get("/app.js", include_in_schema=False)
def javascript():
    return FileResponse(WEB / "app.js", media_type="text/javascript")


@app.get("/estilo.css", include_in_schema=False)
def css():
    return FileResponse(WEB / "estilo.css", media_type="text/css")


@app.get("/saude")
async def saude(request: Request):
    resultados = {}

    for nome, endereco in SERVICOS.items():
        try:
            resposta = await request.app.state.cliente.get(
                f"{endereco}/saude",
                timeout=2.0,
            )
            resultados[nome] = (
                "online" if resposta.status_code == 200 else "indisponivel"
            )
        except httpx.HTTPError:
            resultados[nome] = "indisponivel"

    online = all(valor == "online" for valor in resultados.values())

    return JSONResponse(
        status_code=200 if online else 503,
        content={
            "gateway": "online",
            "status": "online" if online else "degradado",
            "servicos": resultados,
        },
    )


@app.api_route("/{path:path}", methods=METODOS)
async def encaminhar(request: Request, path: str):
    partes = path.split("/", 1)
    prefixo = partes[0]

    if prefixo in ("auth", "usuarios"):
        destino = SERVICOS["usuarios"]
    elif prefixo == "ativos":
        destino = SERVICOS["inventario"]
    elif prefixo in ("chamados", "notificacoes"):
        destino = SERVICOS["chamados"]
    else:
        return JSONResponse(
            status_code=404,
            content={"detail": "Rota não encontrada no API Gateway."},
        )

    url = f"{destino}/{path}"
    if request.url.query:
        url += f"?{request.url.query}"

    cabecalhos = {
        chave: valor
        for chave, valor in request.headers.items()
        if chave.lower() not in {
            "host", "content-length", "connection",
            "keep-alive", "proxy-authenticate",
            "proxy-authorization", "te", "trailers",
            "transfer-encoding", "upgrade",
        }
    }

    try:
        resposta = await request.app.state.cliente.request(
            method=request.method,
            url=url,
            content=await request.body(),
            headers=cabecalhos,
        )

        cabecalhos_resposta = {
            chave: valor
            for chave, valor in resposta.headers.items()
            if chave.lower() in {
                "content-type", "cache-control", "etag", "last-modified"
            }
        }

        return Response(
            content=resposta.content,
            status_code=resposta.status_code,
            headers=cabecalhos_resposta,
        )

    except (httpx.TimeoutException, httpx.ConnectError):
        return JSONResponse(
            status_code=503,
            content={
                "detail": "Serviço temporariamente indisponível. Tente novamente."
            },
        )
