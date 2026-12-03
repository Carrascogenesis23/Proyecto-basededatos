import unittest
from contextlib import nullcontext
from unittest.mock import MagicMock, patch

from app import create_app


class AdminReactivationTests(unittest.TestCase):
    def setUp(self):
        self.app = create_app(
            {
                "TESTING": True,
                "SECRET_KEY": "admin-reactivation-test-key",
                "WTF_CSRF_ENABLED": False,
            }
        )
        self.client = self.app.test_client()
        self.registration_data = {
            "nombre1": "Representante",
            "nombre2": "",
            "apellido1": "Prueba",
            "apellido2": "",
            "correo": "representante@example.invalid",
            "id_acceso": "valid-invitation-code",
            "password": "NuevaClave123",
            "confirm_password": "NuevaClave123",
            "cf-turnstile-response": "test-token",
        }

    def _submit_registration(self, cursor):
        with patch("routes_admin._admin_actual", return_value=None), patch(
            "routes_admin._database_cursor",
            return_value=nullcontext(cursor),
        ), patch("routes_admin.verify_turnstile", return_value=True), patch(
            "routes_admin.generate_password_hash",
            return_value="new-password-hash",
        ):
            return self.client.post("/admin/registro", data=self.registration_data)

    def test_registration_reactivates_inactive_account_for_same_institution_and_email(self):
        cursor = MagicMock()
        cursor.rowcount = 1
        cursor.fetchone.side_effect = [
            {"id_invitacion": 31, "id_institucion": 8},
            {"activa": True},
            None,
            {"id_admin": 12},
        ]
        cursor.fetchall.return_value = [{"id_admin": 12}]

        response = self._submit_registration(cursor)

        self.assertEqual(response.status_code, 302)
        executed_sql = "\n".join(call.args[0] for call in cursor.execute.call_args_list).lower()
        self.assertIn("update invitacion_administrador", executed_sql)
        self.assertIn("update administrador_universidad", executed_sql)
        self.assertNotIn("insert into usuario", executed_sql)
        self.assertNotIn("insert into administrador_universidad", executed_sql)
        self.assertIn("new-password-hash", str(cursor.execute.call_args_list))
        account_lookup = cursor.execute.call_args_list[3]
        self.assertIn("a.id_institucion = %s", account_lookup.args[0])
        self.assertIn("lower(u.correo) = %s", account_lookup.args[0])
        self.assertEqual(
            account_lookup.args[1],
            (8, "representante@example.invalid"),
        )
        with self.client.session_transaction() as session:
            self.assertEqual(session["id_admin"], 12)

    def test_registration_keeps_creating_account_for_a_new_representative(self):
        cursor = MagicMock()
        cursor.fetchone.side_effect = [
            {"id_invitacion": 31, "id_institucion": 8},
            {"activa": True},
            None,
            {"id_usuario": 20},
            {"id_admin": 21},
        ]
        cursor.fetchall.return_value = []

        response = self._submit_registration(cursor)

        self.assertEqual(response.status_code, 302)
        executed_sql = "\n".join(call.args[0] for call in cursor.execute.call_args_list).lower()
        self.assertIn("insert into usuario", executed_sql)
        self.assertIn("insert into administrador_universidad", executed_sql)
        self.assertNotIn("update invitacion_administrador", executed_sql)
        with self.client.session_transaction() as session:
            self.assertEqual(session["id_admin"], 21)

    def test_registration_rejects_an_inactive_institution_before_reactivating_account(self):
        cursor = MagicMock()
        cursor.fetchone.side_effect = [
            {"id_invitacion": 31, "id_institucion": 8},
            {"activa": False},
        ]

        response = self._submit_registration(cursor)

        self.assertEqual(response.status_code, 200)
        executed_sql = "\n".join(call.args[0] for call in cursor.execute.call_args_list).lower()
        self.assertNotIn("update invitacion_administrador", executed_sql)
        self.assertNotIn("update administrador_universidad", executed_sql)
        self.assertEqual(cursor.execute.call_count, 2)


if __name__ == "__main__":
    unittest.main()
