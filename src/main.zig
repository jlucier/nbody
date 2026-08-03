const std = @import("std");
const vaxis = @import("vaxis");
const vec = @import("./vec.zig");

const V2f = vec.V2(f32);
const View = vaxis.widgets.View;

const G: f32 = 10;
const MaxV: f32 = 30;

const Event = union(enum) {
    key_press: vaxis.Key,
    winsize: vaxis.Winsize,
};

const Runtime = struct {
    alloc: std.mem.Allocator,
    tty: vaxis.Tty,
    vx: vaxis.Vaxis,
    // TODO make generic
    loop: vaxis.Loop(Event),
    started: bool = false,
    buffer: [1024]u8 = undefined,

    pub fn init(io: std.Io, alloc: std.mem.Allocator, env: *std.process.Environ.Map) !Runtime {
        var rt: Runtime = undefined;
        rt.alloc = alloc;
        rt.tty = try .init(io, &rt.buffer);
        rt.vx = try vaxis.init(io, alloc, env, .{});
        rt.loop = vaxis.Loop(Event).init(io, &rt.tty, &rt.vx);
        return rt;
    }

    pub fn deinit(self: *Runtime) void {
        if (self.started) self.loop.stop();
        self.vx.deinit(self.alloc, self.tty.writer());
        self.tty.deinit();
    }

    pub fn start(self: *Runtime) !void {
        try self.loop.start();
        self.started = true;

        try self.vx.enterAltScreen(self.tty.writer());
        try self.vx.queryTerminal(self.tty.writer(), .fromSeconds(1));
    }
};

const Particle = struct {
    pos: V2f = .{},
    vel: V2f = .{},
    radius: f32 = 1,
    mass: f32 = 0,
    char: []const u8 = "@",

    pub fn tick(self: *Particle, dt: f32) void {
        self.pos.addMut(self.vel.mul(dt));
    }

    pub fn attract(self: *Particle, dt: f32, o: *Particle) void {
        const dir = o.pos.sub(self.pos);
        const r2 = dir.norm(f32);
        const ru = dir.unit(f32);

        if (r2 <= 1) return;
        const f = G * self.mass * o.mass / r2;
        self.vel.addMut(ru.mul(f / self.mass * dt));
        o.vel.addMut(ru.mul(-f / o.mass * dt));
        self.vel = .{ .x = @min(MaxV, self.vel.x), .y = @min(MaxV, self.vel.y) };
        o.vel = .{ .x = @min(MaxV, o.vel.x), .y = @min(MaxV, o.vel.y) };
    }

    pub fn bounce(self: *Particle, w: f32, h: f32) void {
        if (self.pos.x < 0) {
            self.pos.x *= -1;
            self.vel.x *= -1;
        } else if (self.pos.x >= w) {
            self.pos.x -= self.pos.x - w;
            self.vel.x *= -1;
        }

        if (self.pos.y < 0) {
            self.pos.y *= -1;
            self.vel.y *= -1;
        } else if (self.pos.y >= h) {
            self.pos.y -= self.pos.y - h;
            self.vel.y *= -1;
        }
    }
};

const SimState = struct {
    particles: std.ArrayList(Particle) = .empty,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const alloc = init.arena.allocator();

    // var rt = try Runtime.init(io, alloc, init.environ_map);
    // defer rt.deinit();

    var buffer: [1024]u8 = undefined;
    var tty: vaxis.Tty = try .init(io, &buffer);
    defer tty.deinit();

    var vx = try vaxis.init(io, alloc, init.environ_map, .{});
    defer vx.deinit(alloc, tty.writer());

    var loop = vaxis.Loop(Event).init(io, &tty, &vx);
    try loop.start();
    defer loop.stop();

    try vx.enterAltScreen(tty.writer());
    try vx.queryTerminal(tty.writer(), .fromSeconds(1));

    var state = SimState{};
    try state.particles.append(alloc, .{
        .mass = 1,
        .vel = .{ .x = 20, .y = 10 },
        .char = ".",
    });
    try state.particles.append(alloc, .{
        .mass = 5,
        .pos = .{ .x = 0, .y = 0 },
        // .vel = .{ .x = 2, .y = 20 },
        .char = "M",
    });
    try state.particles.append(alloc, .{
        .mass = 100,
        .pos = .{ .x = 20, .y = 40 },
        .vel = .{ .x = 5, .y = 0 },
        .char = "H",
    });

    // try rt.start();

    const w: u16 = 40;
    const h: u16 = 20;
    var view = try View.init(alloc, .{ .width = w, .height = h });
    defer view.deinit();

    var last_t = std.Io.Clock.Timestamp.now(io, .real);
    while (true) {
        while (try loop.tryEvent()) |event| {
            switch (event) {
                .key_press => |key| if (key.matches('c', .{ .ctrl = true })) return,
                .winsize => |ws| {
                    try vx.resize(alloc, tty.writer(), ws);
                    view = try View.init(alloc, .{ .width = ws.cols, .height = ws.rows });
                },
            }
        }

        const win = vx.window();
        win.clear();
        view.clear();

        var dt: f32 = @floatFromInt(last_t.untilNow(io).raw.toMicroseconds());
        last_t = std.Io.Clock.Timestamp.now(io, .real);
        dt /= std.time.us_per_s;

        for (state.particles.items, 0..) |*p, i| {
            for (state.particles.items[i + 1 ..]) |*o| {
                p.attract(dt, o);
            }
            p.tick(dt);
            p.bounce(@floatFromInt(win.width - 1), @floatFromInt(win.height - 1));

            // p.pos.print();
            view.writeCell(
                @intFromFloat(p.pos.x),
                @intFromFloat(p.pos.y),
                .{ .char = .{ .grapheme = p.char } },
            );
        }

        const mywin = win.child(.{ .border = .{ .where = .all } });
        view.draw(mywin, .{});

        try vx.render(tty.writer());
        try io.sleep(.fromMilliseconds(10), .real);
    }
}
