"""Farm records and CRUD endpoints.

Farms are the root resource: sensors, weather and recommendations all hang off
a farm, and every lookup is scoped to the signed-in owner.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Dict, List, Optional
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from .auth import UserPublic, get_current_user

router = APIRouter(prefix="/farms", tags=["farms"])


class FarmBase(BaseModel):
    name: str = Field(..., min_length=1, max_length=120)
    location: str = Field(..., min_length=1, max_length=200)
    crop: str = Field(..., min_length=1, max_length=80)
    size_hectares: float = Field(..., gt=0, le=100_000)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)


class FarmCreate(FarmBase):
    pass


class FarmUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=1, max_length=120)
    location: Optional[str] = Field(default=None, min_length=1, max_length=200)
    crop: Optional[str] = Field(default=None, min_length=1, max_length=80)
    size_hectares: Optional[float] = Field(default=None, gt=0, le=100_000)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)


class Farm(FarmBase):
    id: str
    owner_id: str
    created_at: datetime
    updated_at: datetime


_FARMS: Dict[str, Farm] = {}


def list_owned_farms(owner_id: str) -> List[Farm]:
    """All farms belonging to one user, oldest first."""

    owned = [farm for farm in _FARMS.values() if farm.owner_id == owner_id]
    return sorted(owned, key=lambda farm: farm.created_at)


def get_owned_farm(farm_id: str, owner_id: str) -> Farm:
    """Return a farm the user owns, or raise 404 without leaking existence."""

    farm = _FARMS.get(farm_id)
    if farm is None or farm.owner_id != owner_id:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Farm not found.",
        )
    return farm


@router.get("", response_model=List[Farm])
def list_farms(current_user: UserPublic = Depends(get_current_user)) -> List[Farm]:
    """List the signed-in user's farms, oldest first."""

    return list_owned_farms(current_user.id)


@router.post("", response_model=Farm, status_code=status.HTTP_201_CREATED)
def create_farm(
    payload: FarmCreate,
    current_user: UserPublic = Depends(get_current_user),
) -> Farm:
    """Register a new farm for the signed-in user."""

    now = datetime.now(timezone.utc)
    farm = Farm(
        id=str(uuid4()),
        owner_id=current_user.id,
        created_at=now,
        updated_at=now,
        **payload.model_dump(),
    )
    _FARMS[farm.id] = farm
    return farm


@router.get("/{farm_id}", response_model=Farm)
def read_farm(
    farm_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> Farm:
    """Fetch one of the signed-in user's farms."""

    return get_owned_farm(farm_id, current_user.id)


@router.patch("/{farm_id}", response_model=Farm)
def update_farm(
    farm_id: str,
    payload: FarmUpdate,
    current_user: UserPublic = Depends(get_current_user),
) -> Farm:
    """Update only the fields that were supplied."""

    farm = get_owned_farm(farm_id, current_user.id)
    changes = payload.model_dump(exclude_unset=True)
    if changes:
        changes["updated_at"] = datetime.now(timezone.utc)
        farm = farm.model_copy(update=changes)
        _FARMS[farm.id] = farm
    return farm


@router.delete("/{farm_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_farm(
    farm_id: str,
    current_user: UserPublic = Depends(get_current_user),
) -> None:
    """Delete a farm and any sensors/readings that belong to it."""

    farm = get_owned_farm(farm_id, current_user.id)

    from .sensors import delete_farm_sensors  # local import avoids a cycle

    delete_farm_sensors(farm.id)
    _FARMS.pop(farm.id, None)
