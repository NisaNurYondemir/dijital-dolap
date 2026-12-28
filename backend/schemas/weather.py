from pydantic import BaseModel


class WeatherCurrentOut(BaseModel):
    temperature_c: float
    precipitation_mm: float
    wind_kmh: float
    code: int
    description: str
    city: str | None = None
    headline: str
    needs_outerwear: bool
    season_hint: str


class WeatherDayOut(BaseModel):
    """İleri bir günün tahmini (öneri ekranındaki hava çubuğu)."""

    temperature_c: float      # gün ortalaması
    description: str
    city: str | None = None
    headline: str             # "Yarın: karlı, -2–4°C"
    needs_outerwear: bool


class CityOut(BaseModel):
    name: str
    admin1: str = ""
    label: str
    latitude: float
    longitude: float
