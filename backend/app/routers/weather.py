"""Current conditions and short-range forecasts for a farm.

The data is generated deterministically from the farm id and the date so the
API works offline. Swap ``_build_forecast`` for a call to a real weather
provider (Open-Meteo, OpenWeather, etc.) when going live.
"""

from __future__ import annotations

import hashlib
import random
from datetime import date, datetime, timedelta, timezone
from typing import List

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel

from .auth import UserPublic, get_current_user
from .farms import Farm, get_owned_farm

router = APIRouter(prefix="/weather", tags=["weather"])


class CurrentWeather(BaseModel):
    farm_id: str
    temperature_c: float
    humidity_pct: float
    rainfall_mm: float
    wind_kph: float
    condition: str
    observed_at: datetime


class ForecastDay(BaseModel):
    day: date
    min_temperature_c: float
    max_temperature_c: float
    rainfall_mm: float
    humidity_pct: float
    condition: str


def _rng(farm: Farm, day: date) -> random.Random:
    digest = hashlib.sha256(f"{farm.id}:{day.isoformat()}".encode("utf-8")).hexdigest()
    return random.Random(int(digest[:16], 16))


def _condition(rainfall_mm: float, humidity_pct: float) -> str:
    if rainfall_mm >= 8:
        return "heavy rain"
    if rainfall_mm >= 2:
        return "light rain"
    if humidity_pct >= 80:
        return "cloudy"
    if humidity_pct >= 65:
        return "partly cloudy"
    return "sunny"


def _base_temperature(farm: Farm) -> float:
    latitude = farm.latitude if farm.latitude is not None else 20.0
    return 31.0 - abs(latitude) * 0.12


def build_forecast(farm: Farm, days: int = 3) -> List[ForecastDay]:
    """Deterministic forecast for the next ``days`` days, starting today."""

    today = datetime.now(timezone.utc).date()
    base = _base_temperature(farm)
    forecast: List[ForecastDay] = []

    for offset in range(days):
        day = today + timedelta(days=offset)
        rng = _rng(farm, day)
        rainy = rng.random() < 0.45
        rainfall = round(rng.uniform(0.5, 22.0), 1) if rainy else 0.0
        humidity = float(round(rng.uniform(50, 95)))
        high = round(base + rng.uniform(-2.0, 5.0), 1)
        low = round(high - rng.uniform(6.0, 12.0), 1)
        forecast.append(
            ForecastDay(
                day=day,
                min_temperature_c=low,
                max_temperature_c=high,
                rainfall_mm=rainfall,
                humidity_pct=humidity,
                condition=_condition(rainfall, humidity),
            )
        )
    return forecast


def build_current_weather(farm: Farm) -> CurrentWeather:
    """Current conditions, derived from today's forecast plus hourly noise."""

    today = build_forecast(farm, days=1)[0]
    rng = _rng(farm, today.day)
    temperature = round(
        (today.min_temperature_c + today.max_temperature_c) / 2 + rng.uniform(-2.0, 2.0),
        1,
    )
    return CurrentWeather(
        farm_id=farm.id,
        temperature_c=temperature,
        humidity_pct=today.humidity_pct,
        rainfall_mm=today.rainfall_mm,
        wind_kph=round(rng.uniform(2.0, 28.0), 1),
        condition=today.condition,
        observed_at=datetime.now(timezone.utc),
    )


@router.get("/{farm_id}", response_model=CurrentWeather)
def get_current_weather(
    farm_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> CurrentWeather:
    """Current conditions for one of the signed-in user's farms."""

    farm = get_owned_farm(farm_id, current_user.id)
    return build_current_weather(farm)


@router.get("/{farm_id}/forecast", response_model=List[ForecastDay])
def get_forecast(
    farm_id: str,
    days: int = Query(default=3, ge=1, le=7),
    current_user: UserPublic = Depends(get_current_user),
) -> List[ForecastDay]:
    """Day-by-day forecast for the next 1-7 days."""

    farm = get_owned_farm(farm_id, current_user.id)
    return build_forecast(farm, days=days)
