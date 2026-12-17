# ZipRide

A static ride-booking demo designed for GitHub Pages. It uses live public map, geocoding, and road-routing services, but it is not connected to Rapido or any ride operator.

## Live data and demo behavior

- Map tiles: OpenStreetMap, with attribution shown on the map.
- Place lookup: Nominatim, only on an explicit route request or device-location action. Requests are cached and spaced at least one second apart; the app does not use autocomplete.
- Road routes and distance: OSRM's public demo routing service.
- Fare cards: estimates from the route distance and the sample rates below; these are not operator quotes.
  - Bike: ₹20 base + ₹9/km
  - Auto: ₹30 base + ₹15/km
  - Cab: ₹50 base + ₹20/km
- Nearby rider markers and counts are randomly simulated and refresh periodically. No driver is contacted.
- The booking and payment controls are demonstrations only; they do not create real bookings or payments.

The public services have their own usage policies, rate limits, and availability. This setup is suitable for a lightweight demo, not a production ride service. Real pricing, dispatch, bookings, and payments need authorized provider APIs and a backend that keeps credentials private.

## Run locally

Open `index.html` in a browser with an internet connection. Browser geolocation requires permission and generally works only on HTTPS or localhost.

## GitHub Pages

The workflow in `.github/workflows/pages.yml` publishes `index.html` to GitHub Pages after pushes to `main`. The repository's Pages source is configured to **GitHub Actions**.
