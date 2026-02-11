
#!/bin/bash
set -e

echo "--- OpenLane 1 (PDK Auto-Correction) ---"

# 1. Activate Python Venv (to use volare)
if [ -d "venv" ]; then
    source venv/bin/activate
else
    echo "Warning: venv not found. Volare might fail."
fi

# 2. Fetch the EXACT PDK version OpenLane wants
# The error message said it expects: dd7771c384ed36b91a25e9f8b314355fc26561be
REQUIRED_HASH="dd7771c384ed36b91a25e9f8b314355fc26561be"

echo "Using Volare to ensure PDK $REQUIRED_HASH is installed..."
# If 'volare' command not found, try python module
if command -v volare &> /dev/null; then
    volare enable $REQUIRED_HASH
else
    python3 -m volare enable $REQUIRED_HASH
fi

# 3. Locate the path
VOLARE_ROOT="$HOME/.volare/volare/sky130/versions"
PDK_HASH_PATH="$VOLARE_ROOT/$REQUIRED_HASH"

if [ ! -d "$PDK_HASH_PATH" ]; then
    echo "ERROR: Could not verify PDK path: $PDK_HASH_PATH"
    echo "Volare download may have failed."
    exit 1
fi

echo "Correct PDK located at: $PDK_HASH_PATH"

# 4. Run OpenLane via Container
sudo podman run --rm -ti \
    -v "$(pwd)":/openlane/designs/phase_unwrap_frontend \
    -v "$PDK_HASH_PATH":/pdk \
    -w /openlane \
    -e PDK_ROOT=/pdk \
    -e PDK=sky130A \
    -e PWD="$(pwd)" \
    docker.io/efabless/openlane:2023.11.03 \
    ./flow.tcl -design phase_unwrap_frontend -tag runs -overwrite

if [ $? -eq 0 ]; then
    echo "--- SUCCESS: ASIC Flow Completed ---"
    echo "Results are in runs/runs/"
else
    echo "--- FAILED ---"
fi
