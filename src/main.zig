const std = @import("std");
const vaxis = @import("vaxis");
const vec = @import("./vec.zig");

const V2f = vec.V2(f32);
const View = vaxis.widgets.View;

const G: f32 = 2; //6.674e-11;
const MaxV: f32 = 30;
const NumParticles = 100;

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

fn attract(a: *Particle, b: *Particle, dt: f32) void {
    const dir = b.pos.sub(a.pos);
    const r2 = dir.norm2(f32) + 0.1; // softening
    const ru = dir.unit(f32);
    const f = G * a.mass * b.mass / r2;

    a.vel.addMut(ru.mul(f / a.mass * dt));
    b.vel.addMut(ru.mul(-f / b.mass * dt));
}

const Particle = struct {
    pos: V2f = .{},
    vel: V2f = .{},
    radius: f32 = 1,
    mass: f32 = 0,
    char: []const u8 = "@",
    color: vaxis.Color = .default,

    pub fn clampVelocity(self: *Particle) void {
        const mag = self.vel.mag(f32);
        if (mag > MaxV) {
            self.vel = self.vel.unit(f32).mul(MaxV);
        }
    }

    pub fn tick(self: *Particle, dt: f32) void {
        self.clampVelocity();
        self.pos.addMut(self.vel.mul(dt));
    }

    pub fn bounce(self: *Particle, w: f32, h: f32) void {
        if (self.pos.x < 0) {
            self.pos.x *= -1;
            self.vel.x *= -1;
        } else if (self.pos.x >= w) {
            self.pos.x = 2 * w - self.pos.x;
            self.vel.x *= -1;
        }

        if (self.pos.y < 0) {
            self.pos.y *= -1;
            self.vel.y *= -1;
        } else if (self.pos.y >= h) {
            self.pos.y = 2 * h - self.pos.y;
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

    const w: u16 = 180;
    const h: u16 = 100;

    var view = try View.init(alloc, .{ .width = w, .height = h });
    defer view.deinit();

    var rng = std.Random.DefaultPrng.init(blk: {
        var seed: u64 = undefined;
        io.random(std.mem.asBytes(&seed));
        break :blk seed;
    });
    const rand = rng.random();

    var state = SimState{};
    // try state.particles.append(alloc, .{
    //     .mass = 1000,
    //     .pos = .{
    //         .x = w / 2,
    //         .y = h / 2,
    //     },
    //     .char = "M",
    // });

    for (0..NumParticles) |i| {
        std.debug.print("{d}: {d}\n", .{ i, rand.float(f32) });
        const m = rand.float(f32) * 100;
        try state.particles.append(
            alloc,
            .{
                .mass = m,
                .pos = .{
                    .x = rand.float(f32) * w,
                    .y = rand.float(f32) * h,
                },
                .vel = .{
                    .x = rand.float(f32) * 4 - 2,
                    .y = rand.float(f32) * 4 - 2,
                },
                .char = if (m > 75) "H" else if (m > 50) "B" else if (m > 25) "b" else if (m > 5) "*" else ".",
                .color = .{
                    .rgb = .{
                        rand.intRangeLessThan(u8, 0, 255),
                        rand.intRangeLessThan(u8, 0, 255),
                        rand.intRangeLessThan(u8, 0, 255),
                    },
                },
            },
        );
    }

    // try rt.start();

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
                attract(p, o, dt);
            }
            p.tick(dt);
            p.bounce(@floatFromInt(win.width - 2), @floatFromInt(win.height - 2));

            view.writeCell(
                @intFromFloat(p.pos.x),
                @intFromFloat(p.pos.y),
                .{ .char = .{ .grapheme = p.char }, .style = .{ .fg = p.color } },
            );
        }

        const mywin = win.child(.{ .border = .{ .where = .all } });
        view.draw(mywin, .{});

        try vx.render(tty.writer());
        try io.sleep(.fromMilliseconds(10), .real);
    }
}
