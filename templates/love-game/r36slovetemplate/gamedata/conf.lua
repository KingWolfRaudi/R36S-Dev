function love.conf(t)
    t.identity = "r36s_love_template"
    t.version = "11.5"
    t.console = false
    t.accelerometerjoystick = false
    t.externalstorage = false
    t.gammacorrect = false

    t.window.title = "R36S LÖVE Template (S1)"
    t.window.width = 640
    t.window.height = 480
    t.window.resizable = false
    t.window.fullscreen = false
    t.window.vsync = 1
    t.window.msaa = 0
    t.window.highdpi = false

    -- Módulos que la plantilla no usa: fuera para ahorrar RAM/CPU.
    t.modules.physics = false
    t.modules.video = false
    t.modules.touch = false
end
