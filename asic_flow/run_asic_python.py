
import openlane
from openlane.flows import SequentialFlow
import os

# Define config loading logic or use "SequentialFlow.load_config" if using simple flow
# Using CLI is easiest, but Python API gives more control.
# Let's stick to CLI wrapper for simplicity in script, or use the API:

def run_flow():
    print("Starting OpenLane 2 Flow (Python)...")
    
    # Check for config
    if not os.path.exists("config.json"):
        print("Error: config.json not found!")
        return

    # Run using the python module command line interface wrapper
    # This is safer than importing internal classes if we just want to run it.
    
    cmd = "python -m openlane.cli --config config.json"
    print(f"Executing: {cmd}")
    
    ret = os.system(cmd)
    
    if ret == 0:
        print("\nSUCCESS: Flow Completed.")
    else:
        print("\nERROR: Flow Failed.")

if __name__ == "__main__":
    run_flow()
