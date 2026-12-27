"""course of the Elderfen Mines entrance tunnel, for mine_entrance.py here (the hole) and in ../maps (the timber)"""
import re, os
t = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mine_entrance.py')).read()
PATH = eval(re.search(r'^PATH = (\[.*?\])', t, re.M)[1]); ROOM = eval(re.search(r'^ROOM = (\(.*?\))', t, re.M)[1])
