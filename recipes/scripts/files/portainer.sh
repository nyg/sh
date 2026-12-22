#!/usr/bin/env sh

set -eu

image=portainer/portainer-ce
old_image=$(docker inspect -f '{{.Image}}' portainer 2>/dev/null || true)

docker pull "$image"

if [ -n "$old_image" ]
then
    docker rm -f portainer
fi

docker run -d -p 8000:8000 -p 9000:9000 --name=portainer --restart=always \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v portainer_data:/data "$image"

if [ -n "$old_image" ] && [ "$old_image" != "$(docker inspect -f '{{.Image}}' portainer)" ]
then
    docker rmi "$old_image"
fi
