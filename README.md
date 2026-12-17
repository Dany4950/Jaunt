<img width="380" height="832" alt="Screenshot 2026-12-17 at 8 29 49 PM" src="https://github.com/user-attachments/assets/06848d7c-4ff7-46f7-a24f-ff41576f71c9" />
# JAUNT --- Elevation-Aware Pedestrian Navigation

Jaunt is a pedestrian-navigation application that computes routes over a
graph built from real OpenStreetMap (OSM) pedestrian infrastructure. Its
routing engine considers pedestrian connectivity and mapped vertical
transitions, enabling standard and elevation-aware route planning.

**Important architecture principle:** routes are computed by Jaunt's
Python routing engine over an OSM-derived graph. Map tiles are used for
visual context; they are not the routing network.

------------------------------------------------------------------------

# 1. Installation and Running Jaunt

## 1.1 Prerequisites

To run the Dockerized backend:

-   Git
-   Docker Desktop
-   Docker Compose (included with Docker Desktop)

To run the Flutter mobile application as well:

-   Flutter SDK
-   Xcode and an iOS Simulator for iOS development, or Android Studio
    and an Android emulator for Android development

Verify the Docker installation:

``` bash
docker --version
docker compose version
```

## 1.2 Clone the repository

``` bash
git clone <YOUR_GITHUB_REPOSITORY_URL>
cd jaunt
```

Make sure the repository includes the required OSM extracts under
`data/osm/`. The backend uses these files to build/load the routing
graph.

## 1.3 Build and start the Dockerized backend

Run this command from the repository root:

``` bash
docker compose up --build -d
```

This builds the backend image and starts the Jaunt API container in the
background.

Check the container status:

``` bash
docker compose ps
```

View backend logs:

``` bash
docker compose logs -f backend
```

Wait for the API server to finish starting.

## 1.4 Verify the installation

Check the health endpoint:

``` bash
curl http://localhost:8000/health
```

A healthy response has this shape:

``` json
{
  "status": "ok",
  "areas_loaded": 2,
  "data_status": "ready"
}
```

The number of loaded areas depends on the OSM datasets included in the
repository and successfully loaded by the backend.

## 1.5 Open the API documentation

Once the container is running:

-   **API base URL:** `http://localhost:8000`
-   **Interactive API documentation:** `http://localhost:8000/docs`

The Swagger UI lets you inspect the available endpoints, submit requests
and view JSON responses in a browser.

## 1.6 Run the Flutter application

The Docker Compose configuration runs the backend API. The Flutter
application is in `frontend/` and is launched separately with the
Flutter SDK.

In another terminal:

``` bash
cd frontend
flutter pub get
```

Run on an iOS Simulator:

``` bash
flutter run \
  --dart-define=API_BASE=http://localhost:8000
```

Run on an Android emulator:

``` bash
flutter run \
  --dart-define=API_BASE=http://10.0.2.2:8000
```

The Android emulator uses `10.0.2.2` to reach services running on the
host machine. The iOS Simulator can use `localhost` for a backend
running on the same Mac.

For a physical device, set `API_BASE` to the host computer's reachable
LAN IP address and ensure that the device can reach port `8000`.

## 1.7 Stop or rebuild the backend

Stop the Docker services:

``` bash
docker compose down
```

Rebuild and start after changing backend code or Docker configuration:

``` bash
docker compose up --build -d
```

### Docker deployment notes

-   The FastAPI backend and routing engine run inside Docker.
-   The API is published on host port `8000`.
-   OSM data is made available to the container through the volume
    configuration in `docker-compose.yml`.
-   The Flutter client is run separately using the Flutter SDK; Docker
    Compose does not launch an iOS or Android simulator.
-   The repository should include the OSM data required to reproduce the
    demonstrated areas.

------------------------------------------------------------------------

# 2. Routing Engine

## 2.1 OSM-derived pedestrian graph

Jaunt builds its routing network from OpenStreetMap ways and nodes. The
graph represents mapped pedestrian infrastructure rather than relying on
the visual map tiles for route calculation.

The High Line extract used during development contains **678 ways and
1,820 nodes**. The graph-building pipeline identifies walkable ways and
creates graph connectivity from their referenced nodes.

Relevant mapped features can include:

-   Footways and pedestrian paths
-   Stairs
-   Elevators
-   Ramps, when present in the source data
-   OSM level and layer information, where available

The completeness of these features depends on OpenStreetMap coverage and
tagging quality.

## 2.2 Graph construction and routing

The backend builds a pedestrian graph from the OSM extract and uses
graph search to find routes between requested origin and destination
points.

The routing engine uses:

-   **Graph representation:** NetworkX
-   **Pathfinding:** A\* search
-   **Input network:** OSM-derived pedestrian ways and nodes
-   **Route constraints and costs:** Routing profile and mapped
    pedestrian/vertical-transition attributes

The graph-building and quality-report scripts are available in
`scripts/`.

Build or refresh graph-derived artifacts and generate a quality report
with:

``` bash
python scripts/build_graph.py
python scripts/quality_report.py high_line
```

Run these from the repository root in an environment with the backend
dependencies installed. Generated graph and quality artifacts are
written to the configured processed-data directory; the quality report
is written under `docs/` according to the script configuration.

## 2.3 Routing modes

Jaunt supports different routing behaviours:

  -----------------------------------------------------------------------
  Mode/profile                        Purpose
  ----------------------------------- -----------------------------------
  Standard 2D                         Finds a pedestrian route using the
                                      standard routing configuration and
                                      graph connectivity.

  Elevation-aware                     Uses mapped vertical relationships
                                      and transition information when
                                      evaluating routes.

  Step-free                           Applies accessibility constraints
                                      to avoid stairs where a valid
                                      mapped alternative exists.

  Compare                             Requests alternative routing
                                      results so their route
                                      characteristics can be inspected
                                      side by side.
  -----------------------------------------------------------------------

The exact availability of a step-free route depends on the graph's
mapped connectivity. If the source data does not contain a valid
accessible connection, the engine cannot infer one safely.

## 2.4 Why level information matters

In places such as the High Line, a bridge or elevated walkway can
overlap a ground-level path in two-dimensional map coordinates. Latitude
and longitude alone may therefore be insufficient to identify the
intended pedestrian path.

Jaunt can use origin and destination level hints, where available, to
disambiguate paths at different mapped levels.

**OSM `layer` and `level` tags are not measured elevation in metres.**
They describe mapped vertical ordering or level information. They should
not be presented as surveyed altitude or as a complete elevation
profile.

## 2.5 Data quality and limitations

Routing quality depends on the underlying OSM data. Potential issues
include:

-   Missing or inconsistent `level` and `layer` tags.
-   Incomplete mapping of stairs, elevators and ramps.
-   Ambiguous connections where paths overlap in two dimensions.
-   Missing measured elevation values.
-   Incorrect or incomplete pedestrian-way connectivity.

Jaunt's graph-quality and transition endpoints help inspect the
available data. Uncertain vertical relationships should be treated as
data limitations, not silently assumed to be valid connections.

------------------------------------------------------------------------

# 3. API Architecture

## 3.1 High-level request flow

The application follows a client-server architecture:

1.  The Flutter client collects the user's routing selections and sends
    an HTTP request.
2.  The FastAPI backend validates the request and selects the requested
    area and routing profile.
3.  The backend uses the OSM-derived pedestrian graph and A\* routing
    engine to calculate the route.
4.  The API returns route geometry and associated route information as
    JSON.
5.  Flutter renders the returned route and related information in the
    mobile interface.

``` text
Flutter mobile application
          |
          | HTTP / JSON
          v
      FastAPI API
          |
          v
  Routing / application logic
          |
          v
   NetworkX pedestrian graph
          |
          v
   OSM ways, nodes and tags
          |
          v
       A* search
          |
          v
 Route result returned as JSON
          |
          v
 Flutter map and route UI
```

## 3.2 API endpoint reference

The backend exposes these endpoints:

  ---------------------------------------------------------------------------
  Method                  Endpoint                    Purpose
  ----------------------- --------------------------- -----------------------
  `GET`                   `/health`                   Backend health and
                                                      loaded-data status

  `GET`                   `/areas`                    List available routing
                                                      areas

  `POST`                  `/route`                    Calculate a pedestrian
                                                      route

  `POST`                  `/route/compare`            Compare routing
                                                      alternatives

  `POST`                  `/navigate/progress`        Update or calculate
                                                      navigation progress

  `GET`                   `/areas/{id}/graph`         Inspect or retrieve
                                                      area graph information

  `GET`                   `/areas/{id}/quality`       Inspect graph data
                                                      quality

  `GET`                   `/areas/{id}/transitions`   Inspect mapped vertical
                                                      transitions
  ---------------------------------------------------------------------------

The interactive OpenAPI/Swagger documentation is available at
`http://localhost:8000/docs` while the backend is running. Use it to
inspect the exact request and response schemas exposed by the
checked-out version of the API.

## 3.3 Example API requests

Health:

``` bash
curl -s http://localhost:8000/health
```

Available areas:

``` bash
curl -s http://localhost:8000/areas
```

High Line graph quality:

``` bash
curl -s http://localhost:8000/areas/high_line/quality
```

High Line vertical transitions:

``` bash
curl -s http://localhost:8000/areas/high_line/transitions
```

Graph information:

``` bash
curl -s http://localhost:8000/areas/high_line/graph
```

### Route comparison example

The following example uses High Line coordinates and level hints from
the development dataset. It requests a step-free comparison:

``` bash
curl -s -X POST http://localhost:8000/route/compare \
  -H 'Content-Type: application/json' \
  -d '{
    "origin": {
      "lat": 40.7447331,
      "lon": -74.0067739
    },
    "destination": {
      "lat": 40.744484,
      "lon": -74.0070064
    },
    "origin_level": 0,
    "destination_level": 2,
    "profile": {
      "name": "step_free"
    }
  }'
```

Inspect the returned JSON for the route alternatives, distance, geometry
and transition details. Request and response schemas can evolve; the
running Swagger documentation is the source of truth for the current API
contract.

A previously observed development result for this scenario was
approximately **59.9 m** for a standard route using a staircase and
**738.3 m** for a step-free alternative using an elevator. Re-run the
request against the final submitted build before treating these figures
as final demonstration results.

------------------------------------------------------------------------

# 4. Flutter Application

The Flutter client provides the mobile interface for interacting with
the routing API.

The interface supports the area and routing selections implemented in
the application, displays the pedestrian map and presents route and
transition information returned by the backend.

The mobile application is intentionally separate from the Dockerized
backend:

-   Docker Compose starts the API and routing engine.
-   Flutter runs on an iOS Simulator, Android emulator or supported
    physical device.
-   `API_BASE` configures the backend URL at Flutter build/run time.

Example:

``` bash
cd frontend
flutter run --dart-define=API_BASE=http://localhost:8000
```

------------------------------------------------------------------------

# 5. Testing and Validation

## 5.1 Backend tests

Create and activate a virtual environment from the repository root, then
install the backend requirements and test dependencies:

``` bash
python3 -m venv .venv
source .venv/bin/activate

pip install -r backend/requirements.txt
pip install pytest httpx

python -m pytest tests -q
```

The backend test suite had **47 passing tests** in the development
environment. Re-run the command on the final commit and update this
statement if the result changes.

## 5.2 Flutter checks

From `frontend/`:

``` bash
flutter pub get
flutter analyze
flutter test
```

Run the application on a simulator or emulator using the commands in the
installation section.

## 5.3 End-to-end demonstration checklist

For the final demonstration:

1.  Start the backend with Docker Compose.
2.  Verify `/health` and list available areas.
3.  Open `http://localhost:8000/docs` and demonstrate the API.
4.  Launch the Flutter application against the Docker backend.
5.  Select an area and request a route.
6.  Compare standard and elevation-aware/step-free results.
7.  Show route geometry and mapped vertical transitions.
8.  Explain the observed difference and any data limitations.

Only demonstrate areas and features that are present and working in the
final repository.

------------------------------------------------------------------------

# 6. Research, Data Sources and Assumptions

## OpenStreetMap

The pedestrian network is derived from OpenStreetMap data. OSM ways,
nodes and tags describe mapped pedestrian paths and features such as
stairs, elevators, ramps and vertical levels.

OSM data is community-maintained and may be incomplete or inconsistently
tagged. The source extract and its attribution/licensing information
should be retained with the submitted project documentation.

## Routing assumptions

-   A route can only use pedestrian connections represented in the
    graph.
-   Vertical transitions depend on the relevant OSM mapping and tags.
-   Level hints may be necessary where paths overlap geographically.
-   A step-free route can only be found when the graph contains a
    connected accessible alternative.
-   Map tiles are a visual layer and do not establish pedestrian
    connectivity.

## Limitations

Jaunt does not infer surveyed elevation from OSM `layer` or `level`
tags. Missing or ambiguous OSM data can affect route availability and
accuracy. Results should therefore be interpreted in the context of the
quality report for each area.

------------------------------------------------------------------------

# 7. Repository Contents and Submission

The repository should include:

-   Complete backend source code.
-   Complete Flutter source code.
-   Dockerfile and `docker-compose.yml`.
-   Required OSM source extracts and attribution.
-   Backend tests.
-   Graph-building and data-quality scripts.
-   README and engineering documentation.

The project submission is accompanied by:

1.  A link to the GitHub repository.
2.  This README with installation, API and routing instructions.
3.  A short demo recording showing the API and routing comparison.
4.  A 1--2 page engineering write-up covering problem understanding,
    assumptions, research, sources, architecture, findings and
    limitations.
