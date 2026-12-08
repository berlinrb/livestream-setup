# Tools for the tests, the graphics and the cutting. The checkout is mounted
# at run time.
FROM ruby:3.4-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends chromium ffmpeg fonts-dejavu-core \
 && rm -rf /var/lib/apt/lists/*
