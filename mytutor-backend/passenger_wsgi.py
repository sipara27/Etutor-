"""
Phusion Passenger WSGI entry point for cPanel "Setup Python App".

Set:
  Application root:         /home/<cpanel-user>/<backend-app-folder>
  Application startup file: passenger_wsgi.py
  Application Entry point:  application
"""

import os
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
if str(BASE_DIR) not in sys.path:
    sys.path.insert(0, str(BASE_DIR))

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "etutor_api.settings")

from etutor_api.wsgi import application  # noqa: E402
