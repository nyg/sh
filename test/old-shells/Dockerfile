FROM debian:12

RUN apt-get update -qq \
    && apt-get install -y -qq autotools-dev bison bsdextrautils bzip2 ca-certificates curl gcc libncurses-dev make > /dev/null

COPY test/old-shells/build.sh /build.sh
RUN sh /build.sh

COPY . /repo
RUN useradd -m user && rm /etc/profile
USER user
CMD ["sh", "/repo/test/old-shells/check.sh"]
