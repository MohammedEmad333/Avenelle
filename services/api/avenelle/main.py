from fastapi import FastAPI

app = FastAPI(
    title="Avenelle API",
    version="0.1.0",
    description="Independent backend for the Avenelle Android companion.",
)


@app.get("/health/live", tags=["health"])
def live() -> dict[str, str]:
    """Report that the API process is running."""
    return {"status": "alive"}


@app.get("/health/ready", tags=["health"])
def ready() -> dict[str, str]:
    """Report readiness for the initial stateless foundation service."""
    return {"status": "ready"}
