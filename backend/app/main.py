from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import settings
from app.routers import auth, farms, recommendations, sensors, weather

app = FastAPI(
    title=settings.APP_NAME,
    description="Smart Agriculture API: farms, sensors, weather and crop advice",
    version="1.0.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://localhost:3000"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

API_PREFIX = "/api/v1"

for module in (auth, farms, sensors, weather, recommendations):
    app.include_router(module.router, prefix=API_PREFIX)


@app.get("/")
def root():
    return {
        "message": "Smart Agriculture API is running!",
        "status": "healthy"
    }


@app.get("/health")
def health_check():
    return {"status": "healthy"}
