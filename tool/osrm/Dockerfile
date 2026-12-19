# Red vial argentina para La Quiaca y Jujuy. Datos © OpenStreetMap contributors.
FROM debian:bookworm-slim AS region
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl osmium-tool
WORKDIR /data
RUN curl -fsSL --retry 3 https://download.geofabrik.de/south-america/argentina-latest.osm.pbf -o argentina.osm.pbf && \
    osmium extract --bbox=-67.6,-24.9,-63.6,-21.5 --strategy=complete_ways \
        -o jujuy.osm.pbf argentina.osm.pbf

FROM ghcr.io/project-osrm/osrm-backend AS graph
COPY --from=region /data/jujuy.osm.pbf /data/jujuy.osm.pbf
RUN osrm-extract -p /opt/car.lua /data/jujuy.osm.pbf && \
    osrm-partition /data/jujuy.osrm && osrm-customize /data/jujuy.osrm

FROM ghcr.io/project-osrm/osrm-backend
COPY --from=graph /data/jujuy.osrm* /data/
EXPOSE 5000
CMD ["osrm-routed", "--algorithm", "mld", "/data/jujuy.osrm"]
