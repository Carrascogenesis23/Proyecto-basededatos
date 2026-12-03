import unittest

from app import create_app


class WelcomePageTests(unittest.TestCase):
    def setUp(self):
        self.app = create_app(
            {
                "TESTING": True,
                "SECRET_KEY": "welcome-page-test-key",
                "WTF_CSRF_ENABLED": False,
            }
        )
        self.client = self.app.test_client()

    def test_root_introduces_both_audiences_and_links_to_main_flows(self):
        response = self.client.get("/")

        self.assertEqual(response.status_code, 200)
        self.assertIn(b"Tu futuro acad", response.data)
        self.assertIn(b"Soy estudiante", response.data)
        self.assertIn(b"Represento una instituci", response.data)
        self.assertRegex(response.data, rb'href="/becas"\s+data-page-transition')
        self.assertIn(b'href="/admin/login"', response.data)
        self.assertIn(b'href="/solicitar-institucion"', response.data)


if __name__ == "__main__":
    unittest.main()
