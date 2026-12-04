#!/usr/bin/env perl

use strict;
use warnings;
use File::Spec;
use FindBin;
use Test::More;

my $cpanfile = File::Spec->catfile( $FindBin::Bin, File::Spec->updir, 'cpanfile' );

plan skip_all => 'cpanfile is not part of the distribution' unless -f $cpanfile;

open my $fh, '<', $cpanfile or die "cannot read $cpanfile: $!";
my ( %requires, %version );
while ( my $line = <$fh> ) {
    next unless $line =~ /^\s*requires\s+'([^']+)'(?:\s*,\s*'([^']+)')?/;
    $requires{ $1 } = 1;
    $version{ $1 } = $2 if defined $2;
}
close $fh;

# The client talks to console.vast.ai and run.vast.ai over HTTPS only, so the
# LWP transport chain needs all three modules; without LWP::Protocol::https a
# fresh install fails on the first request.
for my $module (qw(LWP::UserAgent LWP::Protocol::https HTTP::Request)) {
    ok( $requires{$module}, "$module is a declared prerequisite" );
}

# The tests run subtests without a plan of their own; the implicit
# done_testing() there arrived in Test::More 0.96. perl 5.8.9 ships 0.80,
# which has neither subtest() nor done_testing(), so the version is declared.
cmp_ok( defined $version{'Test::More'} ? $version{'Test::More'} : 0, '>=', 0.96,
    'cpanfile asks for Test::More 0.96, the first with subtests without a plan' );

done_testing;
