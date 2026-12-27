# Run from the repository's root, because the examples use this checkout of the package:
#
#   docker build --file Examples/Dockerfile --build-arg EXAMPLE=VaporServer --tag example .
#   docker run --rm --publish 8080:8080 example
#
# Apple's container tool takes the same arguments.
FROM swift:6.4-trixie AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
    libwpewebkit-2.0-dev libwpebackend-fdo-1.0-dev pkg-config
ARG EXAMPLE
COPY . /SwiftHeadlessBrowser
WORKDIR /SwiftHeadlessBrowser/Examples/$EXAMPLE
RUN swift build -c release && cp "$(swift build -c release --show-bin-path)/App" /server

FROM swift:6.4-trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    libwpewebkit-2.0-1 libwpebackend-fdo-1.0-1 libgles2 ca-certificates \
    && rm -rf /var/lib/apt/lists/* && useradd --create-home app
COPY --from=build /server /usr/local/bin/server
USER app
EXPOSE 8080
CMD ["server"]
