#!/usr/bin/env python3
"""
Client entry point for VK Tunnel Light.
"""
import sys
import os

# Add src directory to Python path
sys.path.insert(0, os.path.join(os.path.dirname(__file__), 'src'))

from client import main

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
