import unittest
from fastapi.testclient import TestClient
from app.main import app

class TestChamados(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)

    def test_saude(self):
        r = self.client.get("/saude")
        self.assertEqual(r.status_code, 200)

    def test_listar_sem_token(self):
        r = self.client.get("/chamados")
        self.assertEqual(r.status_code, 401)

    def test_abrir_sem_token(self):
        r = self.client.post("/chamados", json={
            "titulo": "Teste automatizado",
            "descricao": "Chamado criado para teste",
            "prioridade": "media"
        })
        self.assertEqual(r.status_code, 401)

if __name__ == "__main__":
    unittest.main()
