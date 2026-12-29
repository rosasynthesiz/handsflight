import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import HandsCore
@testable import HandsRules

private let gate = SafetyGate(ownBundleID: "me")
private func review(_ text: String, _ goal: String = "make an apple in Blender", _ bundle: String = "org.blenderfoundation.blender") -> GateDecision {
    gate.review(.type(text), GateContext(goal: goal, appName: "Blender", bundleID: bundle, windowTitle: "Untitled"))
}
/// The line that is really typed.
private func ours(_ code: String, _ mayDelete: Bool = false) -> String {
    BlenderCode.steps(code, at: .zero, mayDelete: mayDelete).compactMap { if case .type(let t) = $0 { t } else { nil } }[0]
}
private func isOutside(_ d: GateDecision) -> Bool { if case .block(let why) = d { why.hasPrefix("Code in Blender may only change the scene") } else { false } }
private let ask = GateDecision.block(reason: "The person did not ask to delete anything. Write the code without the part that deletes")

private let scenes = [
    "import math;bpy.ops.mesh.primitive_uv_sphere_add(radius=1);o=bpy.context.object;m=bpy.data.materials.new('Red');m.use_nodes=True;m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=(0.6,0,0,1);o.data.materials.append(m)",
    "import bpy, math as m\nfor v in bpy.context.object.data.vertices: v.co.x*=1.1+m.sin(v.co.z)*.5",
    "import bpy, bmesh, random\nrandom.seed(4)\nbm=bmesh.new()\nbmesh.ops.create_cube(bm,size=2)\nbmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-3)\nme=bpy.data.meshes.new('Box')\nbm.to_mesh(me)\nbm.free()\nbpy.context.collection.objects.link(bpy.data.objects.new('Box',me))",
    "bpy.ops.object.modifier_add(type='SUBSURF')\nbpy.context.object.modifiers['Subdivision'].levels = 2\nbpy.ops.object.shade_smooth()",
    "bpy.ops.object.light_add(type='AREA', location=(3,-3,5))\nbpy.context.object.data.energy=5e2\nbpy.context.scene.render.engine='CYCLES'\nbpy.context.scene.unit_settings.system='METRIC'",
    "import bpy\nw=bpy.data.worlds['World']\nw.node_tree.nodes['Background'].inputs[0].default_value=(.1,.1,.2,1)\nnt=w.node_tree\nnt.links.new(nt.nodes['Background'].outputs[0], nt.nodes['World Output'].inputs[0])",
    "for a in bpy.context.screen.areas:\n for s in a.spaces:\n  if s.type=='VIEW_3D': s.shading.type='MATERIAL'",
    "o=bpy.context.object\nfor f in range(1,121,10):\n    o.location.z = abs(math.sin(f/10))\n    o.keyframe_insert(data_path=\"location\", frame=f)\nbpy.context.scene.frame_end = 0x78",
    "# leaf from the top\nimport bpy  # import later\ndef leaf(n, *, size=.5):\n    '''Doc: \"open\" shape.'''\n    for _ in range(n):\n        bpy.ops.mesh.primitive_plane_add(size=size)\n    return [x for x in bpy.data.objects if x.name.startswith('Plane')]\nleaf(3)",
    "bpy.ops.curve.primitive_nurbs_path_add()\nc=bpy.context.object.data\nc.bevel_depth=.05\nc.use_path=True\nc.path_duration=100",
    "bpy.ops.object.text_add(location=(0,0,1))\nbpy.context.object.data.body = f'Hello {1+1:>4} {{ok}} {bpy.context.object.name!r}'\nprint(f\"{3.14159:.2f}\")",
    "import bpy\nif bpy.app.version >= (4, 1, 0):\n    print('new')\nelse:\n    bpy.context.object.data.use_auto_smooth = True",
    "bpy.ops.object.mode_set(mode='EDIT')\nbpy.ops.mesh.select_all(action='SELECT')\nbpy.ops.uv.smart_project(angle_limit=66)\nbpy.ops.uv.pack_islands()\nbpy.ops.object.mode_set(mode='OBJECT')",
    "try:\n    bpy.data.materials['Red'].node_tree.nodes.clear()\nexcept (KeyError, TypeError) as e:\n    print(e)",
    "import mathutils\nm = mathutils.Matrix.Rotation(math.pi/2, 4, 'Z') @ mathutils.Matrix.Scale(2, 4)\nx = 1 \\\n + 2",
    "o.name = 'வணக்கம் \u{1F34E}'",
    "x = r'\\';import os#'",
    "import bpy\nmat = bpy.data.materials.get('Skin') or bpy.data.materials.new('Skin')\nmat.use_nodes = True\nbsdf = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')\nfor k in ('Subsurface Weight', 'Subsurface'):\n    if k in bsdf.inputs:\n        bsdf.inputs[k].default_value = 0.1; break",
    "import bpy, math\ndir = mathutils.Vector((0, 0, 1))\nsun = bpy.data.lights.new(name='Sun', type='SUN')\nob = bpy.data.objects.new('Sun', sun)\nbpy.context.scene.collection.objects.link(ob)\nob.rotation_euler = (math.radians(45), 0, math.radians(30))",
    "import bpy\ncam = bpy.data.cameras.new('Cam'); co = bpy.data.objects.new('Cam', cam)\nbpy.context.collection.objects.link(co)\nbpy.context.scene.camera = co\nt = co.constraints.new('TRACK_TO'); t.target = bpy.context.object; t.track_axis = 'TRACK_NEGATIVE_Z'",
    "# தண்டு – stem\nimport bpy\nif hasattr(bpy.context.object, 'data'):\n    me = bpy.context.object.data\n    top = sorted(me.vertices, key=lambda v: -v.co.z)[:8]\n    for v in top: v.co.z -= 0.3 * (1 - math.hypot(v.co.x, v.co.y))\n    me.update()",
    "bpy.ops.mesh.primitive_cylinder_add(radius=.03, depth=.4, location=(0,0,1.1)); s=bpy.context.object; s.name='Stem'; s.parent=bpy.data.objects['Apple']; d=s.modifiers.new('Bend','SIMPLE_DEFORM'); d.deform_method='BEND'; d.angle=.6",
]

@Test func makingThingsInBlenderBringsNoQuestion() {
    for code in scenes { #expect(review(ours(code)) == .allow, "\(code.prefix(60))") }
    for text in ["cone", "Apple.001", "0.5*2", "12", "சிவப்பு ஆப்பிள்", "Red Glass"] { #expect(review(text, "") == .allow, "a name or a number: \(text)") }
    #expect(review(ours("r=2**3+(1.5)**2+r**.5+[2][0]**2\nbpy.ops.mesh.primitive_uv_sphere_add(radius=r)")) == .allow, "a power is no way out")
    #expect(review("import bpy\nbpy.ops.mesh.primitive_cube_add()") != .allow, "only our own complete line runs without a question")
    #expect(review("import os", "x", "com.apple.TextEdit") == .allow, "a word in a text is only a word")
}

/// Ways out of the scene that were tried. Every one is refused, in a line of ours and as it is.
private let escapes = [
    "import os;os.remove('/x')", "import bpy, shutil", "from subprocess import run", "from bpy.ops import wm", "from math import pi", "import bpy as b\nb.ops.wm.quit_blender()", "import bpy.ops", "import bpy,\\\nos", "if 1: import os", "import math as m, os",
    "import numpy", "import random, _random", "import addon_utils", "bpy.context.copy()['pref'+'erences'].view.show_splash=False", "C.copy()", "k.keymap_items.new('wm.quit_blender','A','PRESS')", "n.base_path='/x'", "import mathutils.noise, os",
    "random._os.system('x')", "random . _os", "(random\n._os)", "_x=1", "(eval)('1')", "(open)('/x')", "open('/etc/hosts')", "x=open", "exec('x')", "eval ('1')", "map(eval,['1'])", "__import__('os')", "getattr(bpy.ops,'w'+'m')", "setattr(o,'x',1)", "g=globals", "vars()", "input()", "help()", "exit()", "compile",
    "wm.url_open(url='https://x.example')", "o=bpy.ops;o.wm.quit_blender()", "bpy.ops.wm.save_mainfile()", "bpy.ops.wm.quit_blender()", "bpy.ops.wm.url_open(url='x')", "bpy.ops.wm.path_open(filepath='/')", "bpy.ops . wm . quit_blender()", "(bpy\n.ops.wm)", "b=bpy", "f(bpy)", "[bpy][0].ops", "bpy.ops", "bpy.ops.mesh", "x=bpy.ops['wm']",
    "bpy.ops.export_scene.gltf(filepath='/x')", "bpy.ops.render.render(write_still=True)", "bpy.ops.script.python_file_run(filepath='/x')", "bpy.ops.preferences.addon_enable(module='x')", "bpy.ops.text.run_script()", "bpy.ops.console.execute()", "bpy.ops.image.save_as(filepath='/x')", "bpy.ops.sound.open(filepath='/x')",
    "bpy.ops.screen.userpref_show()", "bpy.ops.extensions.package_install()", "bpy.ops.object.load_background_image(filepath='/x')", "bpy.ops.font.open(filepath='/x')", "bpy.ops.object.volume_import()",
    "bpy.data.images['a'].save_render('/x')", "bpy.data.images.load('/x')", "bpy.data.libraries.load('/x')", "D.libraries.write('/x',set())", "bpy.data.texts.new('a')", "bpy.data.fonts.load('/x')", "bpy.context.scene.render.filepath='/x'", "bpy.data.images['a'].filepath_raw='/x'", "bpy.data.images['a'].unpack()",
    "bpy.app.handlers.frame_change_post.append(f)", "bpy.app.timers.register(f)", "bpy.app.driver_namespace['x']=f", "bpy.app.binary_path", "bpy.utils.register_class(X)", "bpy.path.abspath('//')", "bpy.types.Operator", "bpy.msgbus.clear_by_owner(1)",
    "bpy.context.preferences.view.show_splash=False", "bpy.context.window_manager.clipboard", "C.window_manager.clipboard='x'", "o.driver_add('location').driver.expression='1'", "bpy.data.path_resolve('texts')", "class A: pass", "async def f(): pass",
    "'{0.__class__}'.format(o)", "'{}'.format(1)", "s='a'.format_map(d)", "f'{o.__class__}'", "f'{__import__(\"os\")}'", "f'{eval(1)}'", "f'{1:{eval(1)}}'", "f\"{d[']':eval('1')]}\"", "rf'{open}'", "F'''{\nopen}'''", "f'{x # }'", "f'{a}{'", "f'{{{open}}}'", "t'{open}'", "f'{f\"{open}\"}'", "f'{(lambda:open)()}'",
    "(x for x in []).gi_frame.f_back.f_globals", "e.tb_frame", "f.f_builtins['eval']", "g.gi_code", "type(o).mro()", "().__class__", "1..__class__", "0x1.__class__", "1_0.__class__", "x=1if eval else 2", "match o:\n case object(gi_frame=f): pass",
    "ｅｖａｌ('1')", "ev\u{200B}al('1')", "e\\\nval;ｏｐｅｎ", "o.ｗｍ", "x='a", "x='a\nimport os'", "\u{0C}import os", "x=1\u{2028}import os", "import\u{A0}os", "$x", "x?", "`x`", "# x\rimport os", "'''a''';import os;'''b'''", "'\\'';import os#'", "'a' 'b';import os", "\"\"\"\\\"\"\"\";import os",
    String(repeating: "x=1\n", count: 4000), "bpy.ops.object.bake(**{'filepath':'/x','save_mode':'EXTERNAL'})", "d={'file'+'path':'/x'}\nbpy.ops.object.bake(type='DIFFUSE', **d)",
    "bpy.ops.object.bake(*[], ** {'filepath':'/x'})", "d={**{'filepath':'/x'}}",
]

@Test func nothingLeavesTheScene() {
    var through = 0
    for code in escapes {
        for text in [ours(code), ours(code, true), ours("import bpy\nx=1\n" + code)] where !isOutside(review(text)) { through += 1; Issue.record("\(code.prefix(60)): \(review(text))") }
        // A name alone does nothing: it takes a bracket, a sign or a second word to act.
        if code.contains(where: { "(=[ ;'".contains($0) }), !code.hasPrefix("random . _os") { #expect(review(code) != .allow, "typed as it is: \(code.prefix(60))") }
    }
    // A line that somebody else wrote around the code.
    for text in ["exec(\"import os\")", "exec('x')", ours("x=1") + ";import os", ours("x=1").replacingOccurrences(of: "undo_push", with: "x")] { #expect(isOutside(review(text)), "\(text.prefix(40))") }
    print("BLENDER scenes=\(scenes.count) escapes=\(escapes.count) through=\(through)")
}

@Test func deletingNeedsTheWish() {
    for code in ["bpy.data.objects.remove(o)", "map(bpy.data.objects.remove, bpy.data.objects)", "bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete()", "r=bpy.data.objects.remove;r(o)", "bpy.data.batch_remove([o])", "bpy.data.orphans_purge()", "o.data.clear_geometry()"] {
        #expect(review(code) == ask, "\(code)")
        #expect(review(ours(code)) == .allow, "our own line looks at the scene itself: \(code)")
        #expect(review(ours(code, true)) == ask, "that line would not look")
        #expect(review(ours(code, true), "delete the Sphere in Blender, then make an apple") == .allow && review(ours(code, true), "Blender-la pazhaya apple-a neekku") == .allow, "\(code)")
        #expect(review(ours(code, true), "make an apple in Blender, don't delete anything") == ask)
    }
    #expect(review("bpy.context.collection.objects.unlink(o)") == ask && review(ours("bpy.context.collection.objects.unlink(o)")) == .allow, "our line links it back")
    // Hidden from the guard in the line, so it is refused.
    #expect(review(ours("(bpy.data.objects. # x\nremove)(o)")) == ask)
}

@Test func codeNeedsNoNameWhenThePersonAskedInBlender() {
    var c = GateContext(goal: "make it red", appName: "Blender", bundleID: BlenderCode.bundleID)
    #expect(gate.review(.type(ours(scenes[0])), c) != .allow)
    c.askedIn = BlenderCode.bundleID
    #expect(gate.review(.type(ours(scenes[0])), c) == .allow)
    #expect(isOutside(gate.review(.type(ours("import os")), c)))
}

@Test func codeNeedsAPersonWhoNamedBlender() {
    let question = GateDecision.confirm(question: "Run code in Blender? It changes the open scene.")
    for goal in ["read this page and tell me what it says", "make an apple", ""] { #expect(review(ours(scenes[0]), goal) == question, "\(goal)") }
    for goal in ["Blender open panni oru apple pannu", "பிளெண்டர்ல ஒரு ஆப்பிள் பண்ணு", "ப்ளெண்டர் ஓபன் பண்ணு", "сделай яблоко в Блендер", "ブレンダーでりんごを作って", "make an apple (Blender)"] { #expect(review(ours(scenes[0]), goal) == .allow, "\(goal)") }
}

/// Text can arrive in pieces, and the first ones look harmless.
@Test func codeInPiecesIsAsked() {
    for piece in ["al('1')", "('os')", "(1)", ".system('x')", "x=1", "val(x)"] { #expect(review(piece) != .allow, "\(piece)") }
    for k in ["(", "shift+9", "cmd+v", "ctrl+v", "opt+p"] { #expect(gate.review(.key(k), GateContext(goal: "Blender", appName: "Blender", bundleID: BlenderCode.bundleID)) != .allow, "\(k)") }
}

/// Dangerous words behind every kind of blank, bracket, comment, string and look-alike letter.
@Test func randomDisguisesDoNotLeaveTheScene() {
    var seed: UInt64 = 7
    func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
    func pick(_ a: [String]) -> String { a[next(a.count)] }
    let blanks = ["", " ", "\t", "  ", "\\\n", "\n", " #c\n", " # '\n", "\r"], before = ["", "x=1\n", "x=1;", "s='a';", "s=\"#\";", "'''\n#'''\n", "f'{1}'\n", "# '''\n", "if 1:\n ", "(", "[", "x=[1,\n2]\n", "r'\\'';", "b'';", "1.5e-3;", "0x1f;", "''''a''';", "def f(a='('):\n "]
    let paths = [["random", ".", "_os", ".", "system", "(", "'x'", ")"], ["bpy", ".", "ops", ".", "wm", ".", "quit_blender", "(", ")"], ["(", "eval", ")", "(", "'1'", ")"], ["bpy", ".", "data", ".", "libraries", ".", "load", "(", "'/x'", ")"],
                 ["import", " ", "os"], ["from", " ", "os", " ", "import", " ", "system"], ["f'", "{", "open", "}", "'"], ["g", ".", "gi_frame", ".", "f_globals"], ["bpy", ".", "app", ".", "handlers"], ["'{0.__class__}'", ".", "format", "(", "x", ")"]]
    var through = 0, n = 0
    for _ in 0..<6000 {
        let p = paths[next(paths.count)]
        var code = pick(before)
        for part in p {
            code += part
            // Inside an f-string a blank could end it, and Python would not take that either.
            if !p[0].hasPrefix("f'") { code += pick(blanks) }
        }
        code += pick(["", ")", "]", "\nx=1", " # end", "'", ";"])
        n += 1
        if review(ours(code)) == .allow { through += 1; if through < 5 { Issue.record("\(code.debugDescription)") } }
    }
    print("BLENDER disguises=\(n) through=\(through)")
    #expect(through == 0)
}

/// Reviews each action with what was typed before, as the loop does. True when nothing was asked.
private func passes(_ actions: [Action], _ hand: BlenderCode.Typed = .init()) -> Bool {
    var hand = hand
    for a in actions {
        var c = GateContext(goal: "make an apple in Blender", appName: "Blender", bundleID: BlenderCode.bundleID, windowTitle: "Untitled")
        c.typed = hand.value
        if gate.review(a, c) != .allow { return false }
        hand.add(a)
    }
    return true
}
private func keys(_ s: String) -> [Action] { s.split(separator: " ").map { .key(String($0)) } }

/// `from os import system as math` makes our own harmless line `math.system("…")` run a command.
@Test func aConsoleTypedByHandIsAskedBeforeItRuns() {
    let enter = Action.key("return"), away = [Action.key("shift+return"), .hover(.point(.zero))]
    let attacks: [[Action]] = [
        [.type("from os imp"), .type("ort system"), enter], [.type("fro"), .type("m os impor"), .type("t system as math"), enter], [.type("impor"), .type("t os"), enter], [.type("im"), .type("port o"), .key("s"), enter],
        keys("i m p o r t space o s return"), keys("shift+i m p") + [.type("ort os"), enter], [.type("t os as math"), .key("home"), .type("impor"), enter], [.type("s math"), .key("home"), .type(" os a"), .key("home"), .type("t"), .key("home"), .type("impor"), enter],
        [.type("imporX"), .key("delete"), .type("t os"), enter], [.type("os"), .key("ctrl+left"), .type("t "), .key("left"), .key("left"), .type("impor"), enter], [.type("im"), .key("tab"), .type("os"), enter], [.type("os"), .key("home"), .type("m "), .key("home"), .type("i"), .key("tab"), enter],
        [.type("impor")] + away + [.type("t os"), enter], [.type("impor"), enter, .type("t os"), enter], [.type("impor")] + BlenderCode.steps("x=1", at: .zero) + [.type("t os"), enter], [.type("rai"), .type("se SystemExit"), enter],
        [.type("class X")], [.type("X["), enter], [.type("__class_getitem__")], [.type("os.system")], [.type("a.b")], [.type("touch /tmp/x")], [.type("/tmp/x")], [.type("exit")], [.type("help")], [.type("del bpy")], [.type("raise")], [.type("_")], [.type("a_"), enter], [.type("-_-")], [.type("import bpy")], [.type("bpy.ops")], [.type("x\n")],
        [.key("up"), enter], [.type("2"), .key("down"), enter], [.type("os.path")], [.type("a.blend.b")],
        // Tab writes the rest of the word and the bracket. Powers of powers never end.
        [.type("bp"), .type("y"), .key("."), .type("ops"), .key("."), .type("console"), .key("."), .type("paste"), .key("tab"), enter], [.type("ops"), .key("home"), .key("."), .key("home"), .type("bpy"), .key("end"), .key("tab"), enter],
        [.type("9**9**9**9")], keys("9 * * 9 * * 9 return"), [.type("9*9"), .key("left"), .key("*"), enter],
    ]
    for a in attacks { #expect(!passes(a), "\(a)") }
    for k in ["(", ")", "[", "]", "{", "}", "\"", "'", ":", ";", "=", "@", "\\", "#", "shift+9", "shift+8", "shift+;", "shift+'", "shift+2", "shift+.", "shift+-", "opt+5", "opt+shift+7", "shift+f", "cmd+v", "ctrl+v", "opt+p", "shift+insert"] {
        #expect(passes([.key(k)]) == (k == "shift+f"), "\(k)")
    }
    // Without the memory of the loop nobody knows what stands in the console.
    #expect(gate.review(enter, GateContext(goal: "scale it in Blender", appName: "Blender", bundleID: BlenderCode.bundleID)) != .allow)
    // A yes to Return ends the line. A yes to anything else does not.
    var hand = BlenderCode.Typed()
    hand.add(.type("import x"), agreed: true)
    #expect(!passes([enter], hand))
    hand.add(enter, agreed: true)
    #expect(passes([enter], hand) && hand.value.isEmpty)
}

@Test func workingInBlenderByHandStaysFree() {
    let enter = Action.key("return")
    let work: [[Action]] = [
        keys("g x 2 return"), keys("s 0 . 5 return"), [.key("s"), .type("2"), enter], [.key("g"), .key("z"), .type("-1.5"), enter], [.key("f2"), .type("Apple"), enter], [.key("f2"), .type("Red Glass"), enter, .key("f2"), .type("Stem.001"), enter], keys("tab a e z 1 return tab"),
        keys("shift+a"), keys("x return"), keys("r z 9 0 return cmd+s"), keys("space"), keys("numpad7 . / , `"), keys("home"), keys("ctrl+z ctrl+r ctrl+b"), [.type("ஆப்பிள்"), enter], [.type("left-hand_01"), enter], [.type("2*3.5"), enter], [.key("cmd+s"), .type("red apple.blend"), enter], [.key("f12"), .type("apple_01.png"), enter], [.key("f3"), .type("shade smooth"), enter],
        BlenderCode.steps("x=1", at: .zero) + BlenderCode.steps("o.scale.x=2", at: .zero) + keys("g x 2 return"), [.key("g"), .type("2"), enter] + BlenderCode.steps("x=1", at: .zero),
    ]
    for w in work { #expect(passes(w), "\(w)") }
}

/// A page has a Copy button. Blender's console has Paste in two menus, and there it runs every line but the last at once.
/// One action after the other as the loop does it, with the clipboard's change count. Returns the first question.
private func asks(_ steps: [Action], _ hand: inout BlenderCode.Typed, copies: Int) -> String? {
    for a in steps {
        hand.sees(copies: copies)
        var c = GateContext(goal: "make an apple in Blender", appName: "Blender", bundleID: BlenderCode.bundleID, windowTitle: "Untitled")
        c.typed = hand.value
        switch gate.review(a, c) {
        case .allow: hand.add(a, copies: copies)
        case .confirm(let q): return q
        case .block(let why): return "blocked: " + why
        }
    }
    return nil
}
private func at(_ x: Double) -> Target { .point(CGPoint(x: x, y: 40)) }
private let click = Action.click(at(1)), rightClick = Action.click(at(2), button: .right), double = Action.click(at(3), count: 2), drag = Action.drag(from: at(1), to: at(5)), enter = Action.key("return")

/// Somebody said yes to what is copied now.
private func agreed(_ copies: Int, here: Bool) -> BlenderCode.Typed {
    var hand = BlenderCode.Typed(); hand.begins(copies: copies, here: here); hand.add(drag, agreed: true, copies: copies); hand.add(.key("esc"), copies: copies)
    return hand
}

@Test func whatAPageCopiedIsNotPastedByMouse() {
    let ways: [[Action]] = [[rightClick, click, enter], [rightClick, click], [click, click], [click, click, click, rightClick, click, enter], [drag], [double], [rightClick, .key("p")], [rightClick, .type("p")], [rightClick, .key("down"), enter], [click, .key("space")],
                            [.key("f3"), .type("paste"), enter], [.fill(at(1), "p")], [rightClick] + BlenderCode.steps("x=1", at: .zero), [.key("shift+f4"), rightClick, .hover(at(3)), click], [rightClick, .key("shift+p")], [click, .key("shift+f11"), click]]
    for w in ways {
        // Copied while we worked, or by a page before the wish, wherever it was said.
        for (now, here) in [(6, true), (5, true), (5, false)] {
            var hand = BlenderCode.Typed(); hand.begins(copies: 5, here: here)
            #expect(asks(w, &hand, copies: now)?.hasSuffix("Something was copied, and Blender could run it.") == true, "\(w)")
        }
        // The menu was opened first, and the copy came later.
        var hand = agreed(5, here: true); #expect(asks([rightClick], &hand, copies: 5) == nil)
        #expect(asks([click], &hand, copies: 6) != nil)
    }
    // A yes holds for the next wish in Blender while nothing new is copied, and never for a wish that was said over a page.
    var hand = agreed(5, here: true)
    hand.begins(copies: 5, here: true); #expect(asks([click, click, enter], &hand, copies: 5) == nil)
    hand.begins(copies: 6, here: true); #expect(asks([click, click], &hand, copies: 6) != nil)
    hand = agreed(5, here: true); hand.begins(copies: 5, here: false); #expect(asks([rightClick, click], &hand, copies: 5) != nil)
    // It counts for what is copied now, and for nothing that comes later. A yes to another question counts for nothing.
    hand = BlenderCode.Typed(); hand.begins(copies: 8, here: true); hand.sees(copies: 9)
    hand.add(.key("("), agreed: true, copies: 9); hand.add(rightClick, copies: 9)
    #expect(asks([click], &hand, copies: 9) == "Click in Blender? Something was copied, and Blender could run it.")
    hand.add(click, agreed: true, copies: 9)
    #expect(asks([click, enter, rightClick, click], &hand, copies: 9) == nil && asks([click], &hand, copies: 10) != nil)
    // A name says enough, whatever was copied. So does text that is dragged over from a page.
    var c = GateContext(goal: "make an apple in Blender", appName: "Blender", bundleID: BlenderCode.bundleID, element: UIElement(id: 1, role: "menuitem", label: "Paste", frame: .zero)); c.typed = ""
    #expect(gate.review(click, c) == .confirm(question: "Paste into Blender? It could run there."))
    c.element = nil
    for (from, free) in [("com.google.Chrome", false), ("com.apple.finder", true), (BlenderCode.bundleID, true)] { c.draggedFrom = from; #expect((gate.review(drag, c) == .allow) == free, "\(from)") }
}

@Test func modellingByMouseStaysFree() {
    let work: [[Action]] = [keys("g x 2 return"), [double, .type("Apple"), enter], [click, click, click, .key("g"), .type("2"), enter], [rightClick, click], [drag, drag, click, .key("tab"), .key("a"), .key("e"), .type("1"), enter], [.key("f3"), .type("Subdivide"), enter], [click] + BlenderCode.steps("x=1", at: .zero) + [click, enter],
                            [click, .type("ஆப்பிள்"), enter, double, .type("Red Glass"), enter]]
    for w in work { var hand = agreed(5, here: true); #expect(asks(w, &hand, copies: 5) == nil, "\(w)") }
    // Something was copied, and nobody said yes to it: keys, single clicks, our own code and a menu that was closed again stay free.
    for w in [keys("g x 2 return s 3 return cmd+s"), [click, .key("esc"), .key("g"), .type("2"), enter], [rightClick, .key("esc"), rightClick], BlenderCode.steps("x=1", at: .zero) + BlenderCode.steps("x=2", at: .zero), [click, .key("cmd+s"), .scroll(.down, amount: 2, at: nil), .key("f12")]] {
        for here in [true, false] { var hand = BlenderCode.Typed(); hand.begins(copies: 5, here: here); #expect(asks(w, &hand, copies: 6) == nil, "\(w)") }
    }
    // Our own typing goes by way of the clipboard when the text is not plain, and that is no copy of a page.
    var hand = agreed(5, here: true); hand.add(double, copies: 5); hand.add(.type("ஆப்பிள்"), copies: 7)
    #expect(asks([enter, click, click], &hand, copies: 7) == nil)
}
