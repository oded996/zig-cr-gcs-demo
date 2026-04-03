const std = @import("std");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const port_str = std.process.getEnvVarOwned(allocator, "PORT") catch null;
    defer if (port_str) |p| allocator.free(p);
    const port = if (port_str) |p| try std.fmt.parseInt(u16, p, 10) else 8080;

    const address = try std.net.Address.parseIp("0.0.0.0", port);
    var server = try address.listen(.{ .reuse_address = true });
    defer server.deinit();

    std.debug.print("Server listening on 0.0.0.0:{d}\n", .{port});

    while (true) {
        var conn = try server.accept();
        defer conn.stream.close();

        var buf: [4096]u8 = undefined;
        _ = try conn.stream.read(&buf);

        handleRequest(allocator, conn.stream) catch |err| {
            std.debug.print("Error handling request: {}\n", .{err});
            _ = conn.stream.write("HTTP/1.1 500 Internal Server Error\r\nContent-Length: 21\r\n\r\nInternal Server Error") catch {};
        };
    }
}

fn handleRequest(allocator: std.mem.Allocator, stream: std.net.Stream) !void {
    const token = try getAccessToken(allocator);
    defer allocator.free(token);

    const bucket = std.process.getEnvVarOwned(allocator, "GCS_BUCKET") catch |err| {
        if (err == error.EnvironmentVariableNotFound) {
            std.debug.print("Error: GCS_BUCKET environment variable not set\n", .{});
            _ = stream.write("HTTP/1.1 400 Bad Request\r\nContent-Length: 35\r\n\r\nError: GCS_BUCKET env var not set") catch {};
            return;
        }
        return err;
    };
    defer allocator.free(bucket);

    const object = "hello.txt";
    const content = try fetchGcsFile(allocator, bucket, object, token);
    defer allocator.free(content);

    var response_buf = std.ArrayList(u8).init(allocator);
    defer response_buf.deinit();


    try response_buf.writer().print(
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n{s}",
        .{ content.len, content },
    );

    try stream.writeAll(response_buf.items);
}

fn getAccessToken(allocator: std.mem.Allocator) ![]u8 {
    var client = std.http.Client{ .allocator = allocator };
    defer client.deinit();

    const uri = try std.Uri.parse("http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token");
    
    var body = std.ArrayList(u8).init(allocator);
    defer body.deinit();

    // In 0.13.0, fetch might not have everything in one go or might be different.
    // Let's try the more manual way that's more likely to be stable across 0.13.x
    var server_header_buffer: [4096]u8 = undefined;
    var req = try client.open(.GET, uri, .{
        .server_header_buffer = &server_header_buffer,
        .extra_headers = &.{
            .{ .name = "Metadata-Flavor", .value = "Google" },
        },
    });
    defer req.deinit();

    try req.send();
    try req.finish();
    try req.wait();

    if (req.response.status != .ok) {
        return error.MetadataServerFailure;
    }

    const res_body = try req.reader().readAllAlloc(allocator, 4096);
    defer allocator.free(res_body);

    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, res_body, .{});
    defer parsed.deinit();

    const access_token = parsed.value.object.get("access_token") orelse return error.NoAccessToken;
    return try allocator.dupe(u8, access_token.string);
}

fn fetchGcsFile(allocator: std.mem.Allocator, bucket: []const u8, object: []const u8, token: []const u8) ![]u8 {
    var client = std.http.Client{ .allocator = allocator };
    defer client.deinit();

    const url = try std.fmt.allocPrint(allocator, "https://storage.googleapis.com/storage/v1/b/{s}/o/{s}?alt=media", .{ bucket, object });
    defer allocator.free(url);
    const uri = try std.Uri.parse(url);

    const auth_header = try std.fmt.allocPrint(allocator, "Bearer {s}", .{token});
    defer allocator.free(auth_header);

    var server_header_buffer: [4096]u8 = undefined;
    var req = try client.open(.GET, uri, .{
        .server_header_buffer = &server_header_buffer,
        .extra_headers = &.{
            .{ .name = "Authorization", .value = auth_header },
        },
    });
    defer req.deinit();

    try req.send();
    try req.finish();
    try req.wait();

    if (req.response.status != .ok) {
        return error.GcsFetchFailure;
    }

    return try req.reader().readAllAlloc(allocator, 1024 * 1024);
}
