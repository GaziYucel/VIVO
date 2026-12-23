# ============================================================
# Stage vitro-github: get the Vitro version of this VIVO checkout from GitHub.
# ============================================================
FROM maven:3.9-eclipse-temurin-11 AS vitro-github

RUN apt-get update \
    && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY pom.xml /build/VIVO/

RUN set -e; \
    pom_version() { grep -m1 '<version>' "$1/pom.xml" | sed 's/.*<version>\(.*\)<\/version>.*/\1/'; }; \
    clone_vitro() { rm -rf Vitro; git clone --depth 1 --branch "$1" https://github.com/vivo-project/Vitro.git Vitro; }; \
    VIVO_VERSION=$(pom_version VIVO); \
    case "$VIVO_VERSION" in \
      *-SNAPSHOT) \
        clone_vitro main; \
        if [ "$(pom_version Vitro)" != "$VIVO_VERSION" ]; then \
          clone_vitro "rel-${VIVO_VERSION%.*}-maint"; \
        fi ;; \
      *) clone_vitro "vitro-$VIVO_VERSION" ;; \
    esac

# ============================================================
# Stage vitro: replaced by a local Vitro with --build-context vitro=../Vitro
# ============================================================
FROM scratch AS vitro

COPY --from=vitro-github /build/Vitro /

# ============================================================
# Stage 1 (builder): build this VIVO checkout with the same version of Vitro.
# ============================================================
FROM maven:3.9-eclipse-temurin-11 AS builder

WORKDIR /build

COPY . /build/VIVO
COPY --from=vitro / /build/Vitro

RUN set -e; \
    pom_version() { grep -m1 '<version>' "$1/pom.xml" | sed 's/.*<version>\(.*\)<\/version>.*/\1/'; }; \
    VIVO_VERSION=$(pom_version VIVO); \
    VITRO_VERSION=$(pom_version Vitro); \
    if [ "$VITRO_VERSION" != "$VIVO_VERSION" ]; then \
      echo "ERROR: VIVO is $VIVO_VERSION but Vitro is $VITRO_VERSION" >&2; \
      exit 1; \
    fi

WORKDIR /build/VIVO

RUN --mount=type=cache,target=/root/.m2 \
    mvn clean install -Dvivo-dir=/usr/local/vivo/home -Dapp-name=vivo -Ddefault-theme=wilma

# ============================================================
# Stage 2 (runtime): run the built web app on Tomcat 9,Java 11.
# ============================================================
FROM tomcat:9-jdk11-temurin

RUN apt-get update \
    && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

ARG TDB_FILE_MODE=direct
ARG VIVO_HOME=/usr/local/vivo/home
ARG JAVA_OPTS="-Xmx2g"

ENV TDB_FILE_MODE=${TDB_FILE_MODE}
ENV VIVO_HOME=${VIVO_HOME}
ENV JAVA_OPTS="${JAVA_OPTS} -Dtdb:fileMode=${TDB_FILE_MODE}"

RUN mkdir -p "${VIVO_HOME}"
RUN mkdir /vivo-artifacts

VOLUME ${VIVO_HOME}

COPY --from=builder /build/VIVO/home/src/main/resources/config /vivo-artifacts/home/config
COPY --from=builder /build/VIVO/installer/webapp/target/vivo.war /usr/local/tomcat/webapps/ROOT.war
COPY --from=builder /build/VIVO/start.sh /start.sh

EXPOSE 8080

CMD ["/bin/bash", "/start.sh"]
