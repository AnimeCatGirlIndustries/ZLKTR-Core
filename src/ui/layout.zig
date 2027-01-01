//! That a struct which crosses a thread or a language boundary as it is has no byte of
//! padding the compiler put in: every byte is a field's, so every byte is written.
const std = @import("std");

/// Checked where `T` is declared, for `T` alone: a field's own type checks itself.
pub fn whole(comptime T: type) void {
    comptime {
        var bytes: usize = 0;
        for (std.meta.fieldNames(T)) |name| bytes += @sizeOf(@FieldType(T, name));
        if (bytes != @sizeOf(T)) @compileError(@typeName(T) ++ " has padding that no field names");
    }
}
