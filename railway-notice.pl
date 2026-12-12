# Railway wrapper helper: serves a plain page on $PORT that says what is wrong,
# so a misconfigured deploy explains itself instead of crash-looping.
#
#   perl railway-notice.pl        serve the page until killed
#
# The message comes from RAILWAY_NOTICE. Every path answers 200 (the healthcheck
# path /_up included), so the deploy stays up and the domain shows the page.
# Only core Perl modules: the CouchDB image is Debian, where perl-base is always there.
use strict;
use warnings;
use IO::Socket::IP;
use IO::Socket::INET;

my $port = $ENV{PORT} || 5984;
my $msg  = $ENV{RAILWAY_NOTICE} || 'This service is not configured yet.';
for ($msg) { s/&/&amp;/g; s/</&lt;/g; s/>/&gt;/g; }

my $body = <<"HTML";
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Obsidian LiveSync server: action needed</title>
<style>body{font:16px/1.5 system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:0 1rem;color:#222}
h1{font-size:1.3rem}code{background:#f2f2f2;padding:0 .2em}p.msg{background:#fff4e5;border-left:4px solid #e8a33d;padding:.8rem 1rem}</style>
</head><body>
<h1>The Obsidian LiveSync server (CouchDB) is not running</h1>
<p class="msg">$msg</p>
<p>Fix it in the service's <b>Variables</b> tab on Railway; the change redeploys the service.
Your data on the volume is not touched while this page is shown.</p>
</body></html>
HTML

my $srv = IO::Socket::IP->new(LocalHost => '::', LocalPort => $port, Listen => 16,
                              ReuseAddr => 1, V6Only => 0)
       || IO::Socket::INET->new(LocalAddr => '0.0.0.0', LocalPort => $port, Listen => 16,
                                ReuseAddr => 1, Proto => 'tcp')
       or die "railway-notice: cannot listen on $port: $!\n";
$SIG{PIPE} = 'IGNORE';
$SIG{TERM} = $SIG{INT} = sub { exit 0 };

my $head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n"
         . "Content-Length: " . length($body) . "\r\nConnection: close\r\n\r\n";
while (1) {
  my $c = $srv->accept or next;
  eval {
    local $SIG{ALRM} = sub { die "timeout\n" };
    alarm 5;
    while (defined(my $line = <$c>)) { last if $line =~ /^\r?\n$/; }
    alarm 0;
    print $c $head, $body;
  };
  alarm 0;
  close $c;
}
