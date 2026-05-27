from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    baseline_image: str = "nginx:1.25-bookworm"
    patched_image: str = "nginx-patched:latest"
    baseline_port: int = 18080
    patched_port: int = 18081
    startup_timeout: int = 20

    @property
    def baseline_url(self) -> str:
        return f"http://localhost:{self.baseline_port}"

    @property
    def patched_url(self) -> str:
        return f"http://localhost:{self.patched_port}"

    model_config = {"env_prefix": "", "case_sensitive": False}


settings = Settings()
