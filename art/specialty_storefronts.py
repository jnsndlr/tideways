"""Specialty shells and awnings for northwest_shop_kit.py -- --specialty."""
import math

from coastal_shops import box, rod, cone, flat_roof, window, turned_profile


def doors(x, width, y=-3.04):
    box(x,y,1.36,width,.12,2.72,'Cream')
    for side in (-1,1):
        cx=x+side*width*.245
        box(cx,y-.08,1.36,width*.46,.09,2.57,'DeepTeal')
        box(cx,y-.14,1.69,width*.37,.04,1.76,'Glass')
        box(cx,y-.18,1.10,width*.37,.05,.07,'Brass')


def cinema():
    box(0,0,2.7,8.8,6,5.4,'Clay')
    flat_roof(0,0,5.39,8.8,6)
    # A narrow fluted tower rises above the paired entrance doors.
    bottom=0
    for w,h in [(7.8,5.77),(5.6,6.23),(2.55,7.0)]:
        box(0,-2.865,(bottom+h)/2,w,.32,h-bottom,'Cream')
        box(0,-2.865,h,w+.10,.39,.11,'Honey')
        bottom=h+.055
    for x in (-.54,0,.54):
        top=7.5-abs(x)*.8
        box(x,-3.02,(5+top)/2,.28,.23,top-5,'DeepTeal')
        box(x,-3.16,(5+top)/2,.08,.05,top-5,'Brass')
    for s in (-1,1):
        doors(s*1.50,1.65)
        # Tall glazed poster cases, with a mountain and a setting sun.
        x=s*3.42
        box(x,-3.07,1.6,.96,.16,1.54,'Brass')
        box(x,-3.17,1.6,.80,.05,1.36,'DeepTeal')
        sun=cone(x+.14,-3.22,1.83,.17,.17,.035,'Butter')
        sun.rotation_euler.x=math.pi/2
        for j in (-1,1):
            rod((x+j*.35,-3.22,1.27),(x,-3.22,1.58),.07,'Ivory')
        for z in (3.94,4.20,4.46):
            box(s*2.82,-3.045,z,1.88,.13,.07,'Honey')
    # Ticket kiosk, brass sill and wraparound glazing.
    for z,r,h,c in [(.48,.59,.96,'Vermilion'),(.98,.65,.10,'Brass'),
                    (1.51,.53,.96,'Glass'),(2.06,.61,.14,'Brass')]:
        cone(0,-3.14,z,r,r,h,c,8)
    for x in (-.37,.37):
        box(x,-3.53,1.50,.055,.07,.98,'Cream')
    for y in (-1.4,.65,2):
        box(4.41,y,2.9,.1,.24,4.7,'Kiln')


def cinema_marquee():
    for z,w,d,h,c in [(-.12,6.64,1.76,.16,'Vermilion'),(.10,6.49,1.66,.34,'Ivory'),
                      (.32,6.69,1.82,.13,'Vermilion')]:
        box(0,-d/2,z,w,d,h,c)
    for z in (.04,.17):
        box(0,-1.67,z,6.38,.02,.025,'Dock')
    for j in range(-10,11):
        box(j*.305,-1.79,-.12,.085,.055,.075,'Lamplight')


def arcade():
    # A set-back front wall gives the cabinets real display alcoves.
    box(0,.26,2.42,8,5.48,4.84,'Ink')
    box(0,-2.74,3.88,8,.52,1.92,'Ink')
    for s in (-1,1):
        box(s*3.88,-2.74,1.50,.24,.52,3,'Slate')
        box(s*2.48,-2.76,.29,2.60,.5,.58,'DeepTeal')
        for k,color in enumerate(('Aqua','Petal')):
            x=s*(2.40+k*.31)
            rod((x,-3.045,3.88),(x+s*.52,-3.045,4.52),.13,color)
        for j in range(2):
            x=s*(1.77+j*1.09)
            paint=('Petal','Aqua')[(j+int(s>0))%2]
            box(x,-2.80,.92,.84,.44,.72,'Slate')
            box(x,-2.79,1.65,.81,.39,.80,'Ink')
            box(x,-3.00,1.75,.60,.04,.44,'Reflection')
            box(x,-3.045,1.76,.25,.04,.09,paint)
            box(x,-2.84,2.20,.91,.51,.22,paint)
            box(x,-3.04,1.37,.89,.29,.11,paint)
            cone(x-.20,-3.10,1.49,.055,.055,.15,'Signal',8)
    doors(0,1.79,-2.48)
    flat_roof(0,0,4.87,8,6)
    # Asymmetric illuminated fins, repeated as racing stripes on the side.
    for j,c in enumerate(('Aqua','Petal','Brass')):
        h=1.92-j*.40
        box(-3.55+j*.30,-2.83,4.88+h/2,.19,.37,h,c)
        box(4.02,0,3.52+j*.23,.075,5.9,.09,c)


def arcade_visor():
    box(0,-.59,.02,6.6,1.18,.32,'Ink')
    for z,y,c in [(.15,-1.21,'Aqua'),(-.13,-1.21,'Petal')]:
        box(0,y,z,6.62,.09,.075,c)
        for s in (-1,1):
            box(s*3.30,-.61,z,.08,1.21,.075,c)


def pottery():
    box(0,0,2.42,8,6,4.84,'Cedar')
    for j in range(24):
        box((j-11.5)*.34,-3.025,2.42,.052,.075,4.84,'Dock')
    for s in (-1,1):
        for j in range(17):
            box(s*4.01,(j-8)*.35,2.42,.07,.045,4.84,'Dock')
        window(s*2.44,-3.08,1.93,2.55,1.85)
        box(s*2.44,-3.30,1.16,2.65,.46,.14,'Honey')
        for j,color in enumerate(('Patina','Clay','Cream')):
            x=s*2.44+(j-1)*.64
            bottom=1.24
            h=(.41,.60,.34)[j]
            turned_profile(x,-3.31,[(bottom,.09),(bottom+h*.32,.19),(bottom+h*.63,.18),
                                   (bottom+h*.89,.10),(bottom+h,.12),(bottom+h,.082),
                                   (bottom+h*.77,.068)],12,color)
    doors(0,1.58)
    flat_roof(0,0,4.84,8,6)
    # Raised north-light monitor and a vented brick kiln stack.
    box(-.50,.35,5.49,5.5,3.55,.98,'Cedar')
    window(-.50,-1.46,5.52,5.17,.78)
    for x in (-2.3,-1.42,.42,1.30):
        box(x,-1.61,5.51,.08,.09,.71,'Ivory')
    box(-.50,.35,6.04,5.86,3.83,.20,'Patina')
    box(2.93,1.28,5.54,.78,.84,1.45,'Clay')
    for z in (5.1,5.4,5.7,6.0,6.25):
        box(2.93,1.28,z,.80,.86,.035,'Mortar')
    box(2.93,1.28,6.34,.95,.99,.14,'Kiln')
    cone(2.93,1.28,6.57,.27,.23,.35,'Ink',12)
    cone(2.93,1.28,6.78,.39,.11,.15,'Zinc',12)


def studio_canopy():
    roof=box(0,-.7,.02,6.55,1.47,.12,'Patina')
    roof.rotation_euler.x=.18
    for i in range(-4,5):
        rod((i*.76,0,.21),(i*.76,-1.41,-.05),.055,'Mint')
    box(0,-1.40,-.15,6.65,.15,.19,'Honey')
    for x in (-2.9,2.9):
        rod((x,0,-.73),(x,-1.30,-.18),.16,'Cedar')
