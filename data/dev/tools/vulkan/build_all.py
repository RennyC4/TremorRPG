import sys, pathlib, shutil
sys.path.insert(0, r'C:\Users\jsnip\AppData\Local\Temp\tremor_engine_final\customvk')
import make_custom_vk as m
base=pathlib.Path(r'C:\Users\jsnip\AppData\Local\Temp\tremor_engine_final\customvk')
srcdir=base/'src_latest'
out=base/'out_latest'
if out.exists(): shutil.rmtree(out)
out.mkdir(parents=True)
jobs=[]
def add(src,prog,defs):
    jobs.append((src,prog,defs))
# simple
add('tremor_bird.glsl','tremor_bird',{'FOG':'true'})
add('tremor_lightning.glsl','tremor_lightning',{})
add('tremor_moon.glsl','tremor_moon',{})
add('tremor_sun.glsl','tremor_sun',{})
add('tremor_underwater.glsl','tremor_underwater',{})
add('tremor_skybox.glsl','tremor_skybox',{'FOG':'true'})
add('tremor_worldmap.glsl','tremor_worldmap',{})
add('tremor_far.glsl','tremor_far',{})
add('tremor_spirit.glsl','tremor_spirit',{'FOG':'true','SKELETAL':'1'})
add('tremor_mist.glsl','tremor_mist',{'FOG':'true'})
# falls/lava
for prog in ['tremor_falls','tremor_falls#FOAM','tremor_falls#MIST','tremor_falls#CASC','tremor_falls#CASC#BOIL']:
    add('tremor_falls.glsl',prog,{'FOG':'true'})
for prog in ['tremor_lava','tremor_lava#FALL','tremor_lava#LIT']:
    add('tremor_lava.glsl',prog,{'FOG':'true'})
# terrain
terrdefs={'FOG':'true'}
add('terrain.glsl','terrain',terrdefs)
add('terrain.glsl','terrain#FIELD',terrdefs)
rt_suffixes=['','#CUBE','#PCF','#PCF#CUBE','#SPOT','#PCF#SPOT','#ORTHO','#PCF#ORTHO']
for baseprog in ['terrain#RTLIGHT','terrain#FIELD#RTLIGHT']:
    for suf in rt_suffixes:
        add('terrain.glsl',baseprog+suf,terrdefs)
# rocks/grass
for sh in ['rocks','grass']:
    src=f'tremor_{sh}.glsl'
    d={'FOG':'true'}
    add(src,f'tremor_{sh}',d)
    add(src,f'tremor_{sh}#DEPTHONLY',d)
    add(src,f'tremor_{sh}#CREPUSCULAR',d)
    for suf in rt_suffixes:
        add(src,f'tremor_{sh}#RTLIGHT{suf}',d)
# grass FIELD variants
for prog in ['tremor_grass#FIELD','tremor_grass#FIELD#DEPTHONLY','tremor_grass#FIELD#CREPUSCULAR']:
    add('tremor_grass.glsl',prog,{'FOG':'true'})
for suf in rt_suffixes:
    add('tremor_grass.glsl','tremor_grass#FIELD#RTLIGHT'+suf,{'FOG':'true'})
# plant rtlight
for at in ['>=0.666','>=0.40','>=0.50','>=0.5']:
    for suf in rt_suffixes:
        add('tremor_plant_rtlight.glsl',f'tremor_plant_rtlight#ALPHATEST={at}'+suf,{'FOG':'true'})
# rock
rock_variants=[
    ('',False),
    ('#TOP=1#TOPAT=0.70#TOPSOFT=0.20',True),
    ('#TOP=1#TOPAT=0.40#TOPSOFT=0.12',True),
    ('#TOP=1#TOPAT=0.50#TOPSOFT=0.10',True),
    ('#RSCALE=224.0',False),
    ('#RSCALE=160.0',False),
    ('#RSCALE=192.0',False),
    ('#RSCALE=200.0#LEAFY=1',False),
    ('#RSCALE=110.0#LEAFY=1',False),
    ('#MAPUV=1#TOP=1#TOPAT=0.88#TOPSOFT=0.24#TOPSCALE=150.0',True),
    ('#RSCALE=128.0',False),
]
for rtags,bump in rock_variants:
    add('tremor_rock.glsl','tremor_rock'+rtags,{'FOG':'true'})
    for suf in rt_suffixes:
        d={'FOG':'true'}
        if bump: d['BUMP']='1'
        add('tremor_rock.glsl','tremor_rock#RTLIGHT'+rtags+suf,d)
# water
water_variants=[
    ('tremor_water',0),
    ('tremor_water#SHORE',0),
    ('tremor_water#REFLECT',1),
    ('tremor_water#SHORE#REFLECT',1),
    ('tremor_water#REFRACT#REFLECT',2),
    ('tremor_water#SHORE#REFRACT#REFLECT',2),
    ('tremor_water#WAVE#SHORE#REFRACT#REFLECT',2),
    ('tremor_water#FIELD',0),
    ('tremor_water#FIELD#SHORE',0),
    ('tremor_water#FIELD#REFLECT',1),
    ('tremor_water#FIELD#SHORE#REFLECT',1),
    ('tremor_water#FIELD#REFRACT#REFLECT',2),
    ('tremor_water#FIELD#SHORE#REFRACT#REFLECT',2),
    ('tremor_water#FIELD#WAVE#SHORE#REFRACT#REFLECT',2),
]
for prog,detail in water_variants:
    for p in [prog,prog+'#LIT']:
        add('tremor_water.glsl',p,{'FOG':'true','tremor_water_detail':str(detail)})
# body/foliage
matdefs={'FOG':'true','BUMP':'1','FULLBRIGHT':'1','UPPER':'1','LOWER':'1','REFLECTCUBEMASK':'1','SPECULAR':'1','gl_affinemodels':'0','SKELETAL':'1'}
body_prefix='ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT'
body_rt_prefix='ORM#BODYTINT'
for extra in ['', '#FEMALE', '#CLOTHDYE', '#CLOTHDYE#FEMALE', '#HAIRONLY', '#HAIRONLY#FEMALE']:
    add('tremor_body.glsl','tremor_body#'+body_prefix+extra,matdefs)
    for suf in rt_suffixes:
        add('tremor_body_rtlight.glsl','tremor_body_rtlight#'+body_rt_prefix+extra+suf,matdefs)
for prog in [
    'tremor_foliage#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5',
    'tremor_foliage#LEAF#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5',
    'tremor_foliage#MATTE#ORM#IOR=1.00#NOOCCLUDE',
    'tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE',
]:
    add('tremor_foliage.glsl',prog,matdefs)
for prog in ['tremor_foliage_rtlight#ORM#ALPHATEST=>0.5','tremor_foliage_rtlight#MATTE#ORM']:
    for suf in rt_suffixes:
        add('tremor_foliage_rtlight.glsl',prog+suf,matdefs)
print('jobs',len(jobs))
failed=[]
for i,(src,prog,defs) in enumerate(jobs):
    outname=(m.encode_name(prog) if '#' in prog else prog)+'.fvb'
    try:
        m.build(srcdir/src, out/outname, prog, defs)
    except SystemExit as e:
        print('FAILED',prog,e)
        failed.append(prog)
        if len(failed)>=4:
            break
print('DONE built',len(list(out.glob('*.fvb'))),'failed',len(failed), failed)
