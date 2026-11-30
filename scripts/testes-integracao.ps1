
$ErrorActionPreference = "Stop"

$RaizProjeto = Split-Path -Parent $PSScriptRoot
Set-Location $RaizProjeto

$Base = "http://localhost:8000"
$Resultados = [System.Collections.Generic.List[object]]::new()
$Tokens = @{}
$ChamadoId = $null
$DockerDisponivel = $false

function Registrar($Nome, $Ok, $Detalhe) {
    $resultado = if ($Ok) { "APROVADO" } else { "FALHOU" }

    $Resultados.Add([PSCustomObject]@{
        Teste = $Nome
        Resultado = $resultado
        Detalhe = "$Detalhe"
    })

    $cor = if ($Ok) { "Green" } else { "Red" }
    Write-Host "[$resultado] $Nome - $Detalhe" -ForegroundColor $cor
}

function Requisicao($Metodo, $Rota, $Token = $null, $Body = $null) {
    $headers = @{}

    if ($Token) {
        $headers["Authorization"] = "Bearer $Token"
    }

    $params = @{
        Uri = "$Base$Rota"
        Method = $Metodo
        Headers = $headers
        UseBasicParsing = $true
        TimeoutSec = 10
    }

    if ($null -ne $Body) {
        $params["ContentType"] = "application/json"
        $params["Body"] = ($Body | ConvertTo-Json -Depth 10)
    }

    try {
        $resposta = Invoke-WebRequest @params
        $dados = $null

        if ($resposta.Content) {
            try {
                $dados = $resposta.Content | ConvertFrom-Json
            } catch {}
        }

        return @{
            Status = [int]$resposta.StatusCode
            Dados = $dados
        }
    }
    catch {
        $codigo = 0
        $dados = $null

        if ($_.Exception.Response) {
            try {
                $codigo = [int]$_.Exception.Response.StatusCode
            } catch {}

            try {
                $response = $_.Exception.Response

                if ($response.GetResponseStream) {
                    $stream = $response.GetResponseStream()
                    $reader = New-Object System.IO.StreamReader($stream)
                    $conteudo = $reader.ReadToEnd()
                    $reader.Close()

                    try {
                        $dados = $conteudo | ConvertFrom-Json
                    } catch {}
                }
            } catch {}
        }

        return @{
            Status = $codigo
            Dados = $dados
        }
    }
}

function ExtrairLista($Dados) {
    if ($null -eq $Dados) {
        return @()
    }

    if ($Dados -is [System.Array]) {
        return @($Dados)
    }

    if ($Dados.PSObject.Properties.Name -contains "value") {
        return @($Dados.value)
    }

    return @()
}

Write-Host "`n========== TESTES DE INTEGRACAO ==========" -ForegroundColor Cyan

# Docker
try {
    docker info | Out-Null
    $DockerDisponivel = ($LASTEXITCODE -eq 0)
} catch {
    $DockerDisponivel = $false
}

Registrar "Docker Engine disponível" $DockerDisponivel "Docker acessível: $DockerDisponivel"

# Gateway e interface
$r = Requisicao "GET" "/"
Registrar "Interface web" ($r.Status -eq 200) "HTTP $($r.Status)"

$r = Requisicao "GET" "/saude"
$saude = $r.Dados

$online = $r.Status -eq 200 -and
    $saude.servicos.usuarios -eq "online" -and
    $saude.servicos.inventario -eq "online" -and
    $saude.servicos.chamados -eq "online"

Registrar "Saude dos microsservicos" $online "HTTP $($r.Status)"

# Autenticação
$contas = @(
    @{ Email = "admin@empresa.com"; Nome = "Administrador" },
    @{ Email = "ana@empresa.com"; Nome = "Ana" },
    @{ Email = "bruno@empresa.com"; Nome = "Bruno" },
    @{ Email = "carla@empresa.com"; Nome = "Carla" }
)

foreach ($conta in $contas) {
    $r = Requisicao "POST" "/auth/login" $null @{
        email = $conta.Email
        senha = "Helpdesk2026"
    }

    $token = $null

    if ($r.Dados) {
        $token = $r.Dados.access_token
        if (-not $token) {
            $token = $r.Dados.token
        }
    }

    $ok = $r.Status -eq 200 -and [bool]$token
    Registrar "Login $($conta.Nome)" $ok "HTTP $($r.Status)"

    if ($ok) {
        $Tokens[$conta.Nome] = $token
    }
}

$ana = $Tokens["Ana"]
$admin = $Tokens["Administrador"]

# Identidade
if ($ana) {
    $r = Requisicao "GET" "/auth/eu" $ana
    Registrar "Identificacao da Ana" (
        $r.Status -eq 200 -and $r.Dados.email -eq "ana@empresa.com"
    ) "HTTP $($r.Status)"
} else {
    Registrar "Identificacao da Ana" $false "Login não disponível"
}

# Rotas protegidas
$r1 = Requisicao "GET" "/chamados"
$r2 = Requisicao "GET" "/ativos"

Registrar "Chamados exige autenticacao" ($r1.Status -eq 401) "HTTP $($r1.Status)"
Registrar "Inventario exige autenticacao" ($r2.Status -eq 401) "HTTP $($r2.Status)"

# Consulta de equipamentos
$idAtivoSelecionado = $null
$temAtivo = $false

if ($ana) {
    $r = Requisicao "GET" "/ativos" $ana
    $ativos = @(ExtrairLista $r.Dados)

    Registrar "Consulta de equipamentos" (
        $r.Status -eq 200 -and $ativos.Count -gt 0
    ) "HTTP $($r.Status); encontrados: $($ativos.Count)"

    if ($r.Status -eq 200 -and $ativos.Count -gt 0) {
        $idAtivoSelecionado = [int]$ativos[0].id
        $temAtivo = $idAtivoSelecionado -gt 0
    }
} else {
    Registrar "Consulta de equipamentos" $false "Login da Ana indisponível"
}

# Abertura e listagem de chamados
$body = @{
    titulo = "Teste automatico de integracao"
    descricao = "Chamado criado pela bateria automatizada de testes."
    prioridade = "baixa"
    ativo_id = $idAtivoSelecionado
}

if ($ana -and $temAtivo) {
    $r = Requisicao "POST" "/chamados" $ana $body

    $criado = ($r.Status -eq 201 -or $r.Status -eq 200) -and
        ($r.Dados.ativo_id -eq $idAtivoSelecionado)

    if ($criado -and $r.Dados) {
        $ChamadoId = $r.Dados.id
    }

    Registrar "Abertura de chamado com equipamento" $criado `
        "HTTP $($r.Status); ID $ChamadoId; ativo $idAtivoSelecionado"

    $r = Requisicao "GET" "/chamados" $ana
    $lista = @(ExtrairLista $r.Dados)

    $encontrado = @($lista | Where-Object {
        [int]$_.id -eq [int]$ChamadoId
    }).Count -gt 0

    Registrar "Listagem de chamados da solicitante" (
        $r.Status -eq 200 -and $encontrado
    ) "HTTP $($r.Status)"
} else {
    Registrar "Abertura de chamado com equipamento" $false `
        "Autenticacao ou equipamento indisponivel"

    Registrar "Listagem de chamados da solicitante" $false `
        "Dependia da abertura"
}

# Notificações
if ($ana) {
    $r = Requisicao "GET" "/notificacoes" $ana
    Registrar "Consulta de notificacoes" ($r.Status -eq 200) "HTTP $($r.Status)"
} else {
    Registrar "Consulta de notificacoes" $false "Login indisponível"
}

# Indisponibilidade do Inventário
Write-Host "`n========== TESTE DE INDISPONIBILIDADE ==========" -ForegroundColor Cyan

if ($DockerDisponivel -and $ana -and $temAtivo) {
    $parado = $false

    try {
        docker compose stop inventario

        if ($LASTEXITCODE -ne 0) {
            throw "Não foi possível parar o Inventário."
        }

        $parado = $true
        Start-Sleep -Seconds 3

        $r = Requisicao "GET" "/saude"

        $falhaDetectada = $r.Status -eq 503 -and
            $r.Dados.servicos.inventario -ne "online"

        Registrar "Gateway detecta falha do Inventario" `
            $falhaDetectada "HTTP $($r.Status)"

        $bodyFalha = @{
            titulo = "Teste indisponibilidade automatizado"
            descricao = "Validacao da resposta quando o Inventario esta parado."
            prioridade = "baixa"
            ativo_id = $idAtivoSelecionado
        }

        $r = Requisicao "POST" "/chamados" $ana $bodyFalha

        Registrar "Chamados retorna 503 sem Inventario" `
            ($r.Status -eq 503) "HTTP $($r.Status)"
    }
    catch {
        Registrar "Teste de indisponibilidade" $false $_.Exception.Message
    }
    finally {
        if ($parado) {
            docker compose start inventario

            if ($LASTEXITCODE -ne 0) {
                Write-Host "ATENCAO: nao foi possivel iniciar o Inventario automaticamente." -ForegroundColor Red
            } else {
                Start-Sleep -Seconds 5
            }
        }
    }

    $r = Requisicao "GET" "/saude"

    $recuperado = $r.Status -eq 200 -and
        $r.Dados.servicos.inventario -eq "online"

    Registrar "Recuperacao do Inventario" $recuperado "HTTP $($r.Status)"
} else {
    Registrar "Gateway detecta falha do Inventario" $false `
        "Docker, login ou ativo indisponivel"

    Registrar "Chamados retorna 503 sem Inventario" $false `
        "Pre-requisitos indisponiveis"

    Registrar "Recuperacao do Inventario" $false `
        "Teste de falha nao executado"
}

# Relatório CSV
$caminhoCsv = Join-Path $RaizProjeto "resultado-testes-integracao.csv"

$Resultados | Export-Csv $caminhoCsv -NoTypeInformation -Encoding UTF8

$aprovados = @($Resultados | Where-Object Resultado -eq "APROVADO").Count
$falhas = @($Resultados | Where-Object Resultado -eq "FALHOU").Count

Write-Host "`n========== RESULTADO FINAL ==========" -ForegroundColor Cyan
Write-Host "Aprovados: $aprovados" -ForegroundColor Green
Write-Host "Falhas: $falhas" -ForegroundColor $(if ($falhas -gt 0) { "Red" } else { "Green" })
Write-Host "Total: $($Resultados.Count)"
Write-Host "CSV atualizado: $caminhoCsv"
Write-Host "Script: scripts/testes-integracao.ps1"
Write-Host "`nConfira os containers com: docker compose ps"
