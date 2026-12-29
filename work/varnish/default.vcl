# SPDX-License-Identifier: BSD-2-Clause
vcl 4.1;
import std;
backend default { .host = "127.0.0.1"; .port = "28080"; }
sub vcl_recv {
  if (req.url ~ "^/nocache") { return (pass); }
  if (req.url ~ "^/synth") { return (synth(299, "synthetic")); }
  set req.http.X-Seen = std.toupper("yes");
}
sub vcl_backend_response { set beresp.ttl = 60s; }
sub vcl_deliver { set resp.http.X-Hits = obj.hits; }
