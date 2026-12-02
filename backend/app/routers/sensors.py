"""Soil, climate and water sensors plus their time-series readings.

Sensors belong to a farm, so every endpoint checks farm ownership through
``farms.get_owned_farm``.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Dict, List, Literal, Optional
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field

from .auth import UserPublic, get_current_user
from .farms import get_owned_farm, list_owned_farms

router = APIRouter(prefix="/sensors", tags=["sensors"])

SensorKind = Literal["soil_moisture", "temperature", "humidity", "rainfall", "ph"]

SENSOR_UNITS: Dict[str, str] = {
    "soil_moisture": "%",
    "temperature": "C",
    "humidity": "%",
    "rainfall": "mm",
    "ph": "pH",
}


class SensorCreate(BaseModel):
    farm_id: str
    name: str = Field(..., min_length=1, max_length=120)
    kind: SensorKind
    unit: Optional[str] = Field(default=None, max_length=20)


class Sensor(BaseModel):
    id: str
    farm_id: str
    name: str
    kind: SensorKind
    unit: str
    created_at: datetime


class ReadingCreate(BaseModel):
    value: float = Field(..., ge=-1000, le=1000)
    recorded_at: Optional[datetime] = None


class Reading(BaseModel):
    id: str
    sensor_id: str
    value: float
    unit: str
    recorded_at: datetime


_SENSORS: Dict[str, Sensor] = {}
_READINGS: Dict[str, List[Reading]] = {}


def _as_utc(moment: Optional[datetime]) -> datetime:
    if moment is None:
        return datetime.now(timezone.utc)
    if moment.tzinfo is None:
        return moment.replace(tzinfo=timezone.utc)
    return moment.astimezone(timezone.utc)


def _get_owned_sensor(sensor_id: str, owner_id: str) -> Sensor:
    sensor = _SENSORS.get(sensor_id)
    if sensor is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Sensor not found.",
        )
    get_owned_farm(sensor.farm_id, owner_id)
    return sensor


def get_latest_readings(farm_id: str) -> Dict[str, Reading]:
    """Newest reading per sensor kind for a farm, keyed by kind."""

    latest: Dict[str, Reading] = {}
    for sensor in _SENSORS.values():
        if sensor.farm_id != farm_id:
            continue
        readings = _READINGS.get(sensor.id)
        if not readings:
            continue
        newest = max(readings, key=lambda reading: reading.recorded_at)
        current = latest.get(sensor.kind)
        if current is None or newest.recorded_at > current.recorded_at:
            latest[sensor.kind] = newest
    return latest


def delete_farm_sensors(farm_id: str) -> None:
    """Remove every sensor and reading for a farm (used by farm deletion)."""

    for sensor_id in [s.id for s in _SENSORS.values() if s.farm_id == farm_id]:
        _SENSORS.pop(sensor_id, None)
        _READINGS.pop(sensor_id, None)


@router.post("", response_model=Sensor, status_code=status.HTTP_201_CREATED)
def create_sensor(
    payload: SensorCreate,
    current_user: UserPublic = Depends(get_current_user),
) -> Sensor:
    """Attach a sensor to one of the signed-in user's farms."""

    get_owned_farm(payload.farm_id, current_user.id)
    sensor = Sensor(
        id=str(uuid4()),
        farm_id=payload.farm_id,
        name=payload.name,
        kind=payload.kind,
        unit=payload.unit or SENSOR_UNITS[payload.kind],
        created_at=datetime.now(timezone.utc),
    )
    _SENSORS[sensor.id] = sensor
    _READINGS[sensor.id] = []
    return sensor


@router.get("", response_model=List[Sensor])
def list_sensors(
    farm_id: Optional[str] = Query(default=None),
    current_user: UserPublic = Depends(get_current_user),
) -> List[Sensor]:
    """List sensors across the user's farms, optionally filtered by farm."""

    if farm_id is not None:
        get_owned_farm(farm_id, current_user.id)
    allowed = {farm.id for farm in list_owned_farms(current_user.id)}
    return [
        sensor
        for sensor in _SENSORS.values()
        if sensor.farm_id in allowed and (farm_id is None or sensor.farm_id == farm_id)
    ]



@router.get("/farm/{farm_id}/latest", response_model=Dict[str, Reading])
def latest_farm_readings(
    farm_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> Dict[str, Reading]:
    """Latest value for each sensor kind on a farm."""

    get_owned_farm(farm_id, current_user.id)
    return get_latest_readings(farm_id)


@router.get("/{sensor_id}", response_model=Sensor)
def read_sensor(
    sensor_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> Sensor:
    """Fetch a single sensor."""

    return _get_owned_sensor(sensor_id, current_user.id)


@router.delete("/{sensor_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_sensor(
    sensor_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> None:
    """Remove a sensor and its stored readings."""

    sensor = _get_owned_sensor(sensor_id, current_user.id)
    _SENSORS.pop(sensor.id, None)
    _READINGS.pop(sensor.id, None)


@router.post(
    "/{sensor_id}/readings",
    response_model=Reading,
    status_code=status.HTTP_201_CREATED,
)
def record_reading(
    sensor_id: str,
    payload: ReadingCreate,
    current_user: UserPublic = Depends(get_current_user),
) -> Reading:
    """Append a measurement to a sensor's series."""

    sensor = _get_owned_sensor(sensor_id, current_user.id)
    reading = Reading(
        id=str(uuid4()),
        sensor_id=sensor.id,
        value=payload.value,
        unit=sensor.unit,
        recorded_at=_as_utc(payload.recorded_at),
    )
    _READINGS.setdefault(sensor.id, []).append(reading)
    return reading


@router.get("/{sensor_id}/readings", response_model=List[Reading])
def list_readings(
    sensor_id: str,
    limit: int = Query(default=100, ge=1, le=1000),
    current_user: UserPublic = Depends(get_current_user),
) -> List[Reading]:
    """Return a sensor's most recent readings, newest first."""

    sensor = _get_owned_sensor(sensor_id, current_user.id)
    readings = sorted(
        _READINGS.get(sensor.id, []),
        key=lambda reading: reading.recorded_at,
        reverse=True,
    )
    return readings[:limit]
