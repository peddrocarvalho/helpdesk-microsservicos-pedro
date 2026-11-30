import unittest
from fastapi.testclient import TestClient
from app.main import app

class TestInventario(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)

    def test_saude(self):
        r = self.client.get("/saude")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()["status"], "ok")

    def test_listar_sem_token(self):
        r = self.client.get("/ativos")
        self.assertEqual(r.status_code, 401)

    def test_criar_sem_token(self):
        r = self.client.post("/ativos", json={
            "patrimonio": "TESTE-001",
            "tipo": "notebook",
            "descricao": "Notebook de teste",
            "setor": "TI"
        })
        self.assertEqual(r.status_code, 401)

if __name__ == "__main__":
    unittest.main()
