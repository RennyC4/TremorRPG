"""Where things live. Override with environment variables if needed."""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.environ.get('TREMOR_DATA', os.path.abspath(os.path.join(HERE, '..', '..', '..')))   # .../TremorRPG/data
TEX = os.path.join(DATA, 'textures') + os.sep
OUT = os.environ.get('TREMOR_MAPOUT', os.path.join(HERE, 'build'))                            # compiled files land here, copy to data/bsps
ERICW = os.environ.get('ERICW', '')                                                           # folder with qbsp / vis / light ('' = on PATH)
