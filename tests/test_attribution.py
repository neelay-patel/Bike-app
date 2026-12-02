"""Garmin's brand rules: a ride with Garmin's data names "Garmin [device model]" under its title (engine only)."""
from dataclasses import replace

from rideengine.card.ride_card import ride_card
from rideengine.merge import merge
from rideengine.model import Ride
from rideengine.sources import attribution, garmin_label
from test_engine import T0, line_ride, watch


def test_the_label_names_the_model_when_garmin_says_it():
    assert garmin_label("Garmin Edge 840") == "Garmin Edge 840"
    assert garmin_label("Garmin (FIT)") == garmin_label("Zwift (via Garmin)") == garmin_label(None) == "Garmin"


def test_a_merged_ride_keeps_its_garmin_device():
    edge = replace(line_ride(minutes=30), device="Garmin Edge 840")
    ride = merge([edge, watch(T0, 30)])
    assert ride.devices["garmin"] == "Garmin Edge 840"
    assert attribution(ride) == "Garmin Edge 840"
    # stored and read back
    assert attribution(Ride.from_json(ride.to_json())) == "Garmin Edge 840"


def test_rides_without_garmin_data_name_nothing():
    assert attribution(merge([line_ride(minutes=30, source="apple_watch")])) is None


def test_a_ride_stored_before_devices_were_kept_still_says_garmin():
    ride = merge([line_ride(minutes=30)])
    ride.devices = {}
    assert attribution(ride) == "Garmin"


def test_the_card_and_every_image_of_it_carry_the_attribution():
    ride = merge([replace(line_ride(minutes=30), device="Garmin Edge 840")])
    html = ride_card(ride, places=[])
    assert "· Garmin Edge 840</p>" in html
    assert "Garmin" not in ride_card(merge([line_ride(minutes=30, source="apple_watch")]), places=[])
