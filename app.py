import os
import secrets

from flask import Flask, make_response, render_template
from flask_wtf.csrf import CSRFError, CSRFProtect

from routes_admin import admin_bp
from routes_becas import becas_bp
from routes_estudiante import estudiante_bp
from routes_intercambios import intercambios_bp
from routes_superadmin import superadmin_bp
from password_reset import password_reset_bp

csrf = CSRFProtect()


def create_app(test_config=None):
    app = Flask(__name__)
    environment = os.getenv("APP_ENV", "development").lower()
    secret_key = os.getenv("SECRET_KEY")
    if environment == "production" and not secret_key:
        raise RuntimeError("SECRET_KEY debe configurarse antes de iniciar en producción.")

    app.config.update(
        SECRET_KEY=secret_key or secrets.token_hex(32),
        DEBUG=os.getenv("FLASK_DEBUG", "").lower() == "true",
        SESSION_COOKIE_HTTPONLY=True,
        SESSION_COOKIE_SAMESITE="Lax",
        SESSION_COOKIE_SECURE=environment == "production",
        PUBLIC_BASE_URL=os.getenv("PUBLIC_BASE_URL", ""),
        MAX_CONTENT_LENGTH=11_000_000,
        TURNSTILE_SITE_KEY=os.getenv("TURNSTILE_SITE_KEY", ""),
    )
    if test_config:
        app.config.update(test_config)

    csrf.init_app(app)
    app.register_blueprint(becas_bp)
    app.register_blueprint(intercambios_bp)
    app.register_blueprint(estudiante_bp)
    app.register_blueprint(admin_bp)
    app.register_blueprint(superadmin_bp)
    app.register_blueprint(password_reset_bp)

    @app.errorhandler(CSRFError)
    def handle_csrf_error(error):
        return make_response(
            f"Solicitud rechazada: {error.description}. Recarga la página e inténtalo de nuevo.",
            400,
        )

    @app.after_request
    def add_security_headers(response):
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
        response.headers.setdefault("X-Frame-Options", "SAMEORIGIN")
        return response

    @app.get("/")
    def inicio():
        return render_template("inicio.html")

    return app


app = create_app()


if __name__ == "__main__":
    app.run(debug=app.config["DEBUG"])
