# =============================================================================
# gds_to_png.py: render a GDS to PNG with KLayout (Phase 4, Vu Quoc Anh, SE203519)
# Run: klayout -b -r scripts/gds_to_png.py -rd gds=<file.gds> -rd png=<out.png>
#      [-rd lyp=<layer properties>] [-rd w=1600]
# =============================================================================
import pya
gds = globals().get('gds'); png = globals().get('png'); lyp = globals().get('lyp', '')
w = int(globals().get('w', '1600'))
view = pya.LayoutView()
view.load_layout(gds, True)
if lyp:
    view.load_layer_props(lyp)
view.max_hier()
view.set_config('background-color', '#ffffff')
view.set_config('grid-visible', 'false')
view.set_config('text-visible', 'false')
view.zoom_fit()
view.save_image(png, w, w)
print('wrote', png)
