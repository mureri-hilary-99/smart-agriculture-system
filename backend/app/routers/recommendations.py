"""Actionable recommendations combining sensor readings and weather forecasts.

Recommendations are derived on request (not stored) so they always reflect the
latest soil moisture and the current forecast.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import List, Literal, Optional
from uuid import uuid4

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel

from .auth import UserPublic, get_current_user
from .farms import Farm, get_owned_farm
from .sensors import get_latest_readings
from .weather import build_forecast

router = APIRouter(prefix="/recommendations", tags=["recommendations"])

RecommendationKind = Literal["irrigation", "rain", "heat", "fertilizer"]
Priority = Literal["low", "medium", "high"]

_PRIORITY_ORDER = {"high": 0, "medium": 1, "low": 2}


class Recommendation(BaseModel):
    id: str
    farm_id: str
    kind: RecommendationKind
    priority: Priority
    title: str
    detail: str
    created_at: datetime


def _make(
    farm_id: str,
    kind: RecommendationKind,
    priority: Priority,
    title: str,
    detail: str,
) -> Recommendation:
    return Recommendation(
        id=str(uuid4()),
        farm_id=farm_id,
        kind=kind,
        priority=priority,
        title=title,
        detail=detail,
        created_at=datetime.now(timezone.utc),
    )


def _build_recommendations(farm: Farm) -> List[Recommendation]:
    latest = get_latest_readings(farm.id)
    forecast = build_forecast(farm, days=3)
    rain_next_three_days = round(sum(day.rainfall_mm for day in forecast), 1)
    max_temperature = max(day.max_temperature_c for day in forecast)

    items: List[Recommendation] = []
    soil = latest.get("soil_moisture")

    if soil is None:
        items.append(
            _make(
                farm.id,
                "irrigation",
                "low",
                "No soil moisture data yet",
                "Add a soil moisture sensor to this farm so irrigation advice can "
                "be based on measured conditions.",
            )
        )
    elif soil.value < 25:
        items.append(
            _make(
                farm.id,
                "irrigation",
                "high",
                "Irrigate today",
                f"Soil moisture is {soil.value:g}%, below the 25% stress threshold. "
                "Irrigate today, preferably early morning or late afternoon, and "
                "recheck the sensor afterwards.",
            )
        )
    elif soil.value < 40:
        items.append(
            _make(
                farm.id,
                "irrigation",
                "medium",
                "Irrigate within two days",
                f"Soil moisture is {soil.value:g}%, approaching the dry range. Plan "
                "irrigation within two days unless meaningful rain arrives.",
            )
        )
    elif soil.value > 70:
        items.append(
            _make(
                farm.id,
                "irrigation",
                "low",
                "Hold irrigation",
                f"Soil moisture is {soil.value:g}%, so the root zone is well supplied. "
                "Skip the next irrigation cycle and watch for waterlogging.",
            )
        )
    else:
        items.append(
            _make(
                farm.id,
                "irrigation",
                "low",
                "Moisture is in range",
                f"Soil moisture is {soil.value:g}%, within the healthy 40-70% band. "
                "Keep the current irrigation schedule.",
            )
        )

    if rain_next_three_days >= 10:
        items.append(
            _make(
                farm.id,
                "rain",
                "medium" if rain_next_three_days < 25 else "high",
                "Rain expected - adjust watering",
                f"About {rain_next_three_days:g} mm of rain is forecast over the next "
                "three days. Reduce or postpone irrigation and check drainage before "
                "the heaviest falls.",
            )
        )

    if max_temperature >= 35:
        items.append(
            _make(
                farm.id,
                "heat",
                "high",
                "Heat stress risk",
                f"Forecast highs reach {max_temperature:g}C. Irrigate early, mulch "
                "bare soil and avoid fertiliser application during the hottest part "
                "of the day.",
            )
        )
    elif max_temperature >= 32:
        items.append(
            _make(
                farm.id,
                "heat",
                "medium",
                "Warm spell ahead",
                f"Forecast highs reach {max_temperature:g}C. Monitor {farm.crop} for "
                "wilting and keep irrigation timing in the cooler hours.",
            )
        )

    items.append(
        _make(
            farm.id,
            "fertilizer",
            "low",
            f"Maintain the {farm.crop} feeding schedule",
            "Apply the next scheduled top dressing only if soil moisture is adequate; "
            "never fertilise immediately before heavy rain.",
        )
    )

    return sorted(items, key=lambda item: _PRIORITY_ORDER[item.priority])


@router.get("/{farm_id}", response_model=List[Recommendation])
def get_recommendations(
    farm_id: str,
    kind: Optional[RecommendationKind] = Query(default=None),
    current_user: UserPublic = Depends(get_current_user),
) -> List[Recommendation]:
    """Recommendations for a farm, highest priority first."""

    farm = get_owned_farm(farm_id, current_user.id)
    items = _build_recommendations(farm)
    if kind is not None:
        items = [item for item in items if item.kind == kind]
    return items
