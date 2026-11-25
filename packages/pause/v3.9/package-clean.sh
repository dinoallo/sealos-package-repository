#!/bin/sh
set -eu

# The pause image is stored in the shared in-cluster registry. Removing it
# here could break other packages or a reinstall that expects the image.
echo "pause 3.9 image left in the shared registry"
