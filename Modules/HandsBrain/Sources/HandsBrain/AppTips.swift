import HandsCore

/// What a small model has to be told about an app before it can work there well. Sent only while that app is in front.
enum AppTips {
    static func text(for bundleID: String?) -> String? { bundleID == BlenderCode.bundleID ? blender : nil }

    /// Single keys and clicks in the 3D view go wrong quickly and show nothing in the control list. Code is exact.
    private static let blender = """
    Blender has one more action, for making and changing models:
    code X Y | PYTHON   (X Y is the middle of the 3D view; all of PYTHON on this one line, \\n for a new line)
    Use it instead of keys, menus and the console. Write one code line, then end your answer and look at the result. bpy is loaded.
    - A line at the bottom that begins with CODE ERROR tells what went wrong. Correct it. Without that line the code worked.
    - A plain ball or cylinder is not a model. Take a mesh with many points and move them with formulas until the outline is right: dents, bulges, a narrower end. for v in o.data.vertices: v.co.x, v.co.y, v.co.z. A dent in the top of a round thing: d=(x*x+y*y)**.5; if z>0: z-=0.35*math.exp(-(d/0.35)**2). Smooth faces: p.use_smooth=True for each p in o.data.polygons.
    - Every part gets its own material: m=bpy.data.materials.new('Name'); m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=(R,G,B,1); o.data.materials.append(m)
    - Colours show only with: for a in bpy.context.screen.areas: for s in a.spaces: if s.type=='VIEW_3D': s.shading.type='MATERIAL'
    - Parts must touch: put a stem or a leaf where the surface really is.
    - Look at the picture first. If the model already shows what the task asks for, write done. If not, correct only the part that is wrong.
    - Delete only what the task names. To improve a part, change it or delete only parts that you made. Never use files.
    - Refused: from, getattr, setattr, file paths, and names that begin with _.
    """

    /// Code is longer than a few clicks.
    static func outputTokens(_ normal: Int, for bundleID: String?) -> Int { text(for: bundleID) == nil ? normal : max(normal, 1400) }
}
