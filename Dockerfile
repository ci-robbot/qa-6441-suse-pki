ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG VERSION
COPY kairos-init /kairos-init
RUN /kairos-init -l debug -s install -m generic -t false --version ${VERSION} && /kairos-init -l debug -s init -m generic -t false --version ${VERSION} && rm /kairos-init
