# The image of Cloudflare's own example (examples/container), on the image that Bloodman gets in this test.
FROM ghcr.io/cloudflare/computer-computerd-linux-x64:0.11.6 AS computerd
FROM node:22
RUN apt-get update && apt-get install -y --no-install-recommends fuse3 libfuse2 && rm -rf /var/lib/apt/lists/*
COPY --from=computerd /usr/local/bin/computerd /usr/local/bin/computerd
ENV PORT=8080 MOUNT_POINT=/workspace FUSE_MOUNT=auto
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/computerd"]
