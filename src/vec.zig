const std = @import("std");

fn toSigned(comptime T: type) type {
    const tinfo = @typeInfo(T);
    return switch (tinfo) {
        .int => {
            if (tinfo.int.signedness == .signed) {
                return T;
            }
            return @Int(.signed, tinfo.int.bits);
        },
        .float => T,
        else => @compileError("V2 type needs to be numeric"),
    };
}

pub fn V2(comptime T: type) type {
    return struct {
        x: T = 0,
        y: T = 0,

        pub const ones: V2(T) = .{ .x = 1, .y = 1 };

        pub const ValueT = T;
        const SignedT = toSigned(T);
        const Self = @This();

        pub fn clone(self: *const Self) Self {
            return .{ .x = self.x, .y = self.y };
        }

        pub fn xComp(self: *const Self) Self {
            return .{ .x = self.x };
        }
        pub fn yComp(self: *const Self) Self {
            return .{ .y = self.y };
        }

        pub fn add(self: *const Self, other: Self) Self {
            var new = Self{ .x = self.x, .y = self.y };
            new.addMut(other);
            return new;
        }

        pub fn addMut(self: *Self, other: Self) void {
            self.x += other.x;
            self.y += other.y;
        }

        pub fn sub(self: *const Self, other: Self) Self {
            var new = Self{ .x = self.x, .y = self.y };
            new.subMut(other);
            return new;
        }

        pub fn subMut(self: *Self, other: Self) void {
            self.x -= other.x;
            self.y -= other.y;
        }

        pub fn dot(self: *const Self, other: Self) T {
            return self.x * other.x + self.y * other.y;
        }

        pub fn mul(self: *const Self, v: T) Self {
            return .{
                .x = self.x * v,
                .y = self.y * v,
            };
        }

        pub fn norm2(self: *const Self, comptime FT: type) FT {
            const tmp = self.x * self.x + self.y * self.y;
            return switch (@typeInfo(T)) {
                .int => @floatFromInt(tmp),
                .float => tmp,
                else => @compileError("V2 type needs to be numeric"),
            };
        }

        pub fn mag(self: *const Self, comptime FT: type) FT {
            return std.math.sqrt(self.norm2(FT));
        }

        pub fn unit(self: *const Self, comptime FT: type) V2(FT) {
            const tinfo = @typeInfo(T);
            const x: FT = switch (tinfo) {
                .int => @floatFromInt(self.x),
                .float => self.x,
                else => @compileError("V2 type needs to be numeric"),
            };
            const y: FT = switch (tinfo) {
                .int => @floatFromInt(self.y),
                .float => self.y,
                else => @compileError("V2 type needs to be numeric"),
            };
            const m = self.mag(FT);
            return V2(FT){
                .x = x / m,
                .y = y / m,
            };
        }

        /// Rotate the vector 90 clockwise, without the trig
        pub fn rotateClockwise(self: *const Self) Self {
            return .{
                .x = self.y,
                .y = -self.x,
            };
        }

        pub fn rotateCounterClockwise(self: *const Self) Self {
            return .{
                .x = -self.y,
                .y = self.x,
            };
        }

        pub fn asSigned(self: *const Self) V2(SignedT) {
            return self.asType(SignedT);
        }

        pub fn asType(self: *const Self, comptime OT: type) V2(OT) {
            return V2(OT){
                .x = Self.myTypeToOther(OT, self.x),
                .y = Self.myTypeToOther(OT, self.y),
            };
        }

        pub fn equal(self: *const Self, other: Self) bool {
            return self.x == other.x and self.y == other.y;
        }

        /// Return whether the vector is inside the bounds of a grid ranging
        /// from 0,x and 0,y
        pub fn inGridBounds(self: *const Self, x: T, y: T) bool {
            return self.x >= 0 and self.x < x and self.y >= 0 and self.y < y;
        }

        pub fn print(self: *const Self) void {
            std.debug.print("<V2 {d},{d}>\n", .{ self.x, self.y });
        }

        fn myTypeToOther(comptime O: type, v: T) O {
            const ot = @typeInfo(O);
            return switch (@typeInfo(T)) {
                .int => {
                    return switch (ot) {
                        .int => @intCast(v),
                        .float => @floatFromInt(v),
                        else => @compileError("V2 type needs to be numeric"),
                    };
                },
                .float => {
                    return switch (ot) {
                        .int => @intFromFloat(v),
                        .float => @floatCast(v),
                        else => @compileError("V2 type needs to be numeric"),
                    };
                },
                else => @compileError("V2 type needs to be numeric"),
            };
        }

        const NeighborIterator = struct {
            v: Self,
            i: usize = 0,
            nrows: usize,
            ncols: usize,

            pub fn next(self: *NeighborIterator) ?Self {
                while (self.i < 4) {
                    var next_v: ?Self = null;

                    // this logic is implmented in a way that should work and be safe regardless
                    // of whether the T is signed or unsigned
                    switch (self.i) {
                        0 => {
                            if (self.v.x >= 1) {
                                next_v = .{ .x = self.v.x - 1, .y = self.v.y };
                            }
                        },
                        1 => {
                            if (self.v.x + 1 < self.ncols) {
                                next_v = .{ .x = self.v.x + 1, .y = self.v.y };
                            }
                        },
                        2 => {
                            if (self.v.y >= 1) {
                                next_v = .{ .x = self.v.x, .y = self.v.y - 1 };
                            }
                        },
                        3 => {
                            if (self.v.y + 1 < self.nrows) {
                                next_v = .{ .x = self.v.x, .y = self.v.y + 1 };
                            }
                        },
                        else => unreachable,
                    }

                    self.i += 1;
                    if (next_v) |ret| {
                        return ret;
                    }
                }
                return null;
            }
        };

        /// Return all four cardinal direction neighbors of the vector, no checking
        /// for bounds / overflows
        pub fn neighbors(self: *const Self) [4]Self {
            return .{
                // left
                .{ .x = self.x - 1, .y = self.y },
                // right
                .{ .x = self.x + 1, .y = self.y },
                // up
                .{ .x = self.x, .y = self.y - 1 },
                // down
                .{ .x = self.x, .y = self.y + 1 },
            };
        }

        /// Returns an iterator over neighbors in grid bounds
        pub fn iterNeighborsInGridBounds(
            self: *const Self,
            ncols: usize,
            nrows: usize,
        ) NeighborIterator {
            return .{
                .v = self.*,
                .nrows = nrows,
                .ncols = ncols,
            };
        }
    };
}
