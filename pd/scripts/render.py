# KLayout batch: GDS -> 4 PNGs <out>_{full,metal,cells,zoom}.png (klayout -zz -r render.py -rd gds=.. -rd out=.. -rd lyp=..)
import os
try:
    import pya
except ImportError:
    import klayout.lay as pya

METAL = {(68, 20), (69, 20), (70, 20), (71, 20), (72, 20),
         (68, 44), (69, 44), (70, 44), (71, 44)}                      # met1-5 + vias
CELLS = {(64, 20), (65, 20), (65, 44), (66, 20), (67, 20), (67, 44)}  # nwell, diff, tap, poly, li1, licon
SIZE = 2400


def show(lv, keep):
    it = lv.begin_layers()
    while not it.at_end():
        lp = it.current()
        if not lp.has_children():
            lp.visible = keep is None or (lp.source_layer, lp.source_datatype) in keep
            lv.set_layer_properties(it, lp)
        it.next()


lv = pya.LayoutView()
lv.load_layout(gds, True)
if "lyp" in globals() and os.path.exists(lyp):
    lv.load_layer_props(lyp)
else:
    lv.add_missing_layers()
lv.max_hier()
lv.set_config("background-color", "#ffffff")
lv.set_config("grid-visible", "false")
lv.set_config("text-visible", "false")

base = out[:-4] if out.endswith(".png") else out
box = lv.cellview(0).layout().top_cell().dbbox()

for name, keep in (("full", None), ("metal", METAL), ("cells", CELLS)):
    show(lv, keep)
    lv.zoom_fit()
    lv.save_image(f"{base}_{name}.png", SIZE, SIZE)
    print("wrote", f"{base}_{name}.png")

show(lv, None)
c = box.center()
lv.zoom_box(pya.DBox(c.x - 20, c.y - 20, c.x + 20, c.y + 20))
lv.save_image(f"{base}_zoom.png", SIZE, SIZE)
print("wrote", f"{base}_zoom.png")
