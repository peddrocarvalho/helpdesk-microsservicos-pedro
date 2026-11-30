import unittest
from fastapi.testclient import TestClient
from app.main import app

class TestUsuarios(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)

    def test_saude(self):
        r = self.client.get("/saude")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()["status"], "online")

    def test_login_invalido(self):
        r = self.client.post("/auth/login", json={
            "email": "nao-existe@teste.com",
            "senha": "SenhaErrada123"
        })
        self.assertEqual(r.status_code, 401)

    def test_eu_sem_token(self):
        r = self.client.get("/auth/eu")
        self.assertEqual(r.status_code, 401)

if __name__ == "__main__":
    unittest.main()
