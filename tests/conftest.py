import sys, pathlib
root = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(root / "backend"), str(root / "tests" / "fixtures")]
import pytest
import synthetic
from jaunt.osm_graph import build_graph


@pytest.fixture(scope="session")
def g():
    return build_graph(synthetic.osm(), "synthetic_test_only")
