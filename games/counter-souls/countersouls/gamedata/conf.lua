function love.conf(t)
    t.identity = "countersouls"
    t.version = "11.5"
    t.console = false
    t.accelerometerjoystick = false
    t.externalstorage = false
    t.gammacorrect = false

    t.window.title = "Counter Souls"
    t.window.width = 640
    t.window.height = 480
    t.window.resizable = true
    t.window.minwidth = 320
    t.window.minheight = 240
    t.window.vsync = 1
    t.window.msaa = 0
    t.window.highdpi = false

    -- Modulos que el juego no usa.
    t.modules.physics = false
    t.modules.video = false
end
