"""Keep all app bundles, including staging copies, outside Spotlight search."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build.noindex'
DIST = ROOT / 'dist.noindex'
DEVELOPMENT = ROOT / 'private' / 'development.noindex'
