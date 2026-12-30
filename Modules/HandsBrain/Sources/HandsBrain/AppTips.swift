import HandsCore

/// What a small model has to be told about an app or a kind of work before it can do it well. Sent only when it is needed.
enum AppTips {
    static func text(for bundleID: String?, _ r: BrainRequest? = nil) -> String? {
        bundleID == BlenderCode.bundleID ? blender : r.map(draws) == true ? pen : nil
    }

    /// The person asks for a drawing, or one is under way. In other languages than these the two pen lines of the prompt have to do.
    private static func draws(_ r: BrainRequest) -> Bool {
        if r.history.contains(where: { $0.who == .hands && ($0.text.hasPrefix("draw ") || $0.text.hasPrefix("trace ")) }) { return true }
        let said = ([r.goal] + r.history.filter { $0.who == .user }.map(\.text)).joined(separator: " ").lowercased()
        return said.contains(#/\b(draws?|drawing|sketch|traced?|tracing|portraits?|doodles?)\b/#) || words.contains(where: said.contains)
    }
    private static let words = ["வரை", "ட்ரா", "ட்ரேஸ்", "ஸ்கெட்ச்", "varai", "चित्र", "ड्रॉ", "स्केच", "dibuj", "retrato", "desenh", "zeichne", "zeichnung", "skizz", "dessin", "disegn", "ritratt",
                                "рису", "портрет", "ارسم", "رسم", "çiz", "gambar", "画", "描", "素描", "スケッチ", "그려", "그림"]

    /// Many single clicks make a poor picture. The app sees the lines of a photo better than a model can say them.
    private static let pen = """
    Drawing with a pen, in Canva and in other drawing apps:
    - First choose the pen. When it is dark already, leave the colour alone. For a fine drawing make the line thin: in Canva the button "Settings" below "Color" opens a panel. Click only that and end your answer. In the next one fill the slider "Weight" with 2.
    - A person or a thing that a picture on the screen shows: use trace, one line. The first box lies exactly round that picture, without a frame. The second box is the empty page. Never copy it with draw.
    - A picture that lies on the page itself: put both boxes round it. After that delete the picture under the drawing, if the task put it there.
    - Without a picture use draw, 20 to 60 lines, 5 to 12 points each: first the large outline, then the parts, then small details. The points lie on the page only. Give a point twice for a sharp corner. End a closed shape where it began.
    - Write trace alone, and only when you see the empty page in the picture.
    - When trace or draw has run, look at the page. If the drawing is there, write done. Never trace a second time.
    """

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

    /// Code and many pen lines are longer than a few clicks.
    static func outputTokens(_ normal: Int, for bundleID: String?, _ r: BrainRequest? = nil) -> Int {
        switch text(for: bundleID, r) { case nil: normal; case pen: max(normal, 2400); default: max(normal, 1400) }
    }
}
