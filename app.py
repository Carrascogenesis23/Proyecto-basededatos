import os
import secrets

from flask import Flask, redirect, url_for

from routes_admin import admin_bp
from routes_becas import becas_bp
from routes_estudiante import estudiante_bp
from routes_intercambios import intercambios_bp


def create_app():
    app = Flask(__name__)
    app.config["SECRET_KEY"] = os.getenv("SECRET_KEY") or secrets.token_hex(32)
    app.config["MAX_CONTENT_LENGTH"] = 10 * 1024 * 1024
    app.register_blueprint(becas_bp)
    app.register_blueprint(intercambios_bp)
    app.register_blueprint(estudiante_bp)
    app.register_blueprint(admin_bp)

    @app.get("/")
    def inicio():
        return redirect(url_for("becas.listar_becas"))

    return app


app = create_app()


if __name__ == "__main__":
    app.run(debug=True)
