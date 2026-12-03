import unittest
from contextlib import nullcontext
from datetime import datetime
from unittest.mock import MagicMock, patch

from app import create_app


class InstitutionClosureTests(unittest.TestCase):
    def setUp(self):
        self.app = create_app(
            {
                "TESTING": True,
                "SECRET_KEY": "institution-closure-test-key",
                "WTF_CSRF_ENABLED": False,
            }
        )
        self.client = self.app.test_client()
        self.admin = {"id_admin": 7, "id_institucion": 8}
        self.superadmin = {"id_superadmin": 3, "correo": "reviewer@example.invalid"}

    def test_closure_request_requires_a_meaningful_reason(self):
        with patch("routes_admin._admin_actual", return_value=self.admin), patch(
            "routes_admin._database_cursor"
        ) as database_cursor:
            response = self.client.post(
                "/admin/institucion/solicitar-cierre",
                data={"motivo_cierre": "salida"},
            )

        self.assertEqual(response.status_code, 302)
        database_cursor.assert_not_called()

    def test_admin_panel_renders_closure_request_form(self):
        cursor = MagicMock()
        cursor.fetchall.side_effect = [[], [], []]
        cursor.fetchone.return_value = None
        admin = {
            "id_admin": 7,
            "id_institucion": 8,
            "nombre1": "Representante",
            "apellido1": "Prueba",
            "institucion": "Universidad de Prueba",
            "pais": "Honduras",
        }

        with patch("routes_admin._admin_actual", return_value=admin), patch(
            "routes_admin._database_cursor",
            return_value=nullcontext(cursor),
        ):
            response = self.client.get("/admin/")

        self.assertEqual(response.status_code, 200)
        self.assertIn(b"Cierre de la instituci\xc3\xb3n", response.data)
        self.assertIn(b'action="/admin/institucion/solicitar-cierre"', response.data)
        self.assertIn(b'name="csrf_token"', response.data)

    def test_active_admin_can_submit_only_one_pending_closure_request(self):
        cursor = MagicMock()
        cursor.fetchone.side_effect = [
            {"activa": True, "activo": True},
            None,
        ]
        with patch("routes_admin._admin_actual", return_value=self.admin), patch(
            "routes_admin._database_cursor",
            return_value=nullcontext(cursor),
        ):
            response = self.client.post(
                "/admin/institucion/solicitar-cierre",
                data={"motivo_cierre": "La institución dejará de participar."},
            )

        self.assertEqual(response.status_code, 302)
        executed_sql = "\n".join(
            call.args[0] for call in cursor.execute.call_args_list
        ).lower()
        self.assertIn("insert into solicitud_cierre_institucion", executed_sql)
        self.assertEqual(cursor.execute.call_count, 3)

    def test_superadmin_approval_deactivates_access_without_deleting_history(self):
        cursor = MagicMock()
        cursor.fetchone.side_effect = [
            {"id_institucion": 8, "estado": "pendiente"},
            {"activa": True},
        ]
        with patch(
            "routes_superadmin._superadmin_actual",
            return_value=self.superadmin,
        ), patch(
            "routes_superadmin._database_cursor",
            return_value=nullcontext(cursor),
        ):
            response = self.client.post(
                "/superadmin/cierres/12/decision",
                data={"decision": "aprobada", "notas_revision": "Verificado."},
            )

        self.assertEqual(response.status_code, 302)
        executed_sql = "\n".join(
            call.args[0] for call in cursor.execute.call_args_list
        ).lower()
        self.assertIn("set activa = false", executed_sql)
        self.assertIn("set activo = false", executed_sql)
        self.assertIn("update invitacion_administrador", executed_sql)
        self.assertIn("update solicitud_cierre_institucion", executed_sql)
        self.assertNotIn("delete from institucion", executed_sql)

    def test_superadmin_page_renders_pending_closure_decision(self):
        closure_request = {
            "id_solicitud_cierre": 12,
            "id_institucion": 8,
            "nombre_institucion": "Universidad de Prueba",
            "pais": "Honduras",
            "id_admin_solicitante": 7,
            "nombre1": "Representante",
            "apellido1": "Prueba",
            "correo": "representante@example.invalid",
            "motivo": "La institución dejará de participar.",
            "estado": "pendiente",
            "fecha_solicitud": datetime(2026, 12, 1, 10, 0),
            "fecha_revision": None,
            "notas_revision": None,
            "activa": True,
        }

        with patch(
            "routes_superadmin._superadmin_actual",
            return_value=self.superadmin,
        ), patch("routes_superadmin._load_requests", return_value=[]), patch(
            "routes_superadmin._load_closure_requests",
            return_value=[closure_request],
        ):
            response = self.client.get("/superadmin/solicitudes")

        self.assertEqual(response.status_code, 200)
        self.assertIn(b"Solicitudes de cierre de instituciones", response.data)
        self.assertIn(b"Universidad de Prueba", response.data)
        self.assertIn(b"/superadmin/cierres/12/decision", response.data)
        self.assertIn(b"Aprobar cierre", response.data)

    def test_closure_decision_route_requires_superadmin(self):
        response = self.client.post(
            "/superadmin/cierres/12/decision",
            data={"decision": "aprobada"},
        )

        self.assertEqual(response.status_code, 302)
        self.assertIn("/superadmin/login", response.headers["Location"])


if __name__ == "__main__":
    unittest.main()
