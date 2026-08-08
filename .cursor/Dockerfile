# Cloud Agent base image for the reporting-service (SSRS/PBIRS SOAP client).
#
# The project targets Java 1.7 source/target and relies on the JAXB/JAX-WS
# runtime bundled with the JDK (the pom excludes the standalone JAXB runtime),
# and its Eclipse .classpath pins JavaSE-1.8. OpenJDK 8 is therefore the correct
# toolchain: it compiles the 1.7 source level and runs the CXF client. Maven is
# the build tool.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        openjdk-8-jdk-headless \
        maven \
        git \
        curl \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Force JDK 8 as the active toolchain regardless of any JRE pulled in
# transitively by the maven package.
ENV JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64
ENV PATH="${JAVA_HOME}/bin:${PATH}"

# The ubuntu:24.04 image already ships a non-root "ubuntu" user (uid 1000).
USER ubuntu
WORKDIR /home/ubuntu
