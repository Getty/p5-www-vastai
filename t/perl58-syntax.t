#!/usr/bin/env perl

use strict;
use warnings;
use B ();
use File::Find ();
use File::Spec;
use FindBin;
use Test::More;

# perl 5.8 has no defined-or operator: its parser reads // as an empty search
# pattern, so a single // in lib/ or in the test helpers keeps the whole
# distribution from compiling there. Perl compiles // and //= to the dor and
# dorassign ops, so their absence from every sub we ship holds that line on
# any perl.
my %DEFINED_OR = map { $_ => 1 } qw(dor dorassign);

my $ROOT = File::Spec->rel2abs( File::Spec->catdir( $FindBin::Bin, File::Spec->updir ) );
my @LIBS = map { File::Spec->catdir( $ROOT, @{$_} ) } [ 'lib' ], [ 't', 'lib' ];

unshift @INC, @LIBS;

my %file_of;    # absolute path => path relative to the distribution root
for my $lib (@LIBS) {
    File::Find::find(
        {
            no_chdir => 1,
            wanted   => sub {
                return unless /\.pm\z/ && -f $_;
                # %INC keys always use '/', File::Spec paths use '\' on
                # Windows: a key of the other form makes perl compile the
                # file a second time.
                my $rel = join '/', File::Spec->splitdir( File::Spec->abs2rel( $File::Find::name, $lib ) );
                require $rel;
                $file_of{ $INC{$rel} } = File::Spec->abs2rel( $File::Find::name, $ROOT );
            },
        },
        $lib,
    );
}

ok( scalar( keys %file_of ) > 0, 'found the modules of lib/ and t/lib/' );

my %offenders;    # file => { sub name => 1 }
my %seen;
_scan_stash( 'main::', \%seen, \%offenders );

for my $file ( sort values %file_of ) {
    my @subs = sort keys %{ $offenders{$file} || {} };
    ok( !@subs, "$file uses no defined-or (perl 5.8 cannot parse it)" )
        or diag( "defined-or in: @subs" );
}

done_testing;

# Walks every package below $stash and checks each sub that was compiled from
# one of our files.
sub _scan_stash {
    my ( $stash, $seen, $offenders ) = @_;

    no strict 'refs';
    for my $name ( keys %{$stash} ) {
        if ( $name =~ /::\z/ ) {
            next if $name eq 'main::';
            my $inner = $stash eq 'main::' ? $name : "$stash$name";
            next if $seen->{"stash $inner"}++;
            _scan_stash( $inner, $seen, $offenders );
            next;
        }
        my $glob = \${$stash}{$name};
        next unless ref $glob eq 'GLOB' && defined *{$glob}{CODE};
        _scan_cv( B::svref_2object( *{$glob}{CODE} ), "$stash$name", $seen, $offenders );
    }
    return;
}

sub _scan_cv {
    my ( $cv, $label, $seen, $offenders ) = @_;

    return if $cv->XSUB || !${ $cv->ROOT } || $seen->{ ${$cv} }++;
    my $file = $file_of{ $cv->FILE } or return;
    _scan_op( $cv->ROOT, $cv, $label, $file, $seen, $offenders );
    return;
}

sub _scan_op {
    my ( $op, $cv, $label, $file, $seen, $offenders ) = @_;

    return unless ${$op};
    $offenders->{$file}{$label} = 1 if $DEFINED_OR{ $op->name };

    # an anonymous sub (a Moo default, a sort helper) lives in the pad of
    # the sub that creates it
    if ( $op->name eq 'anoncode' ) {
        my ( undef, $pad ) = $cv->PADLIST->ARRAY;
        my $inner = ( $pad->ARRAY )[ $op->targ ];
        _scan_cv( $inner, "$label (anonymous sub)", $seen, $offenders )
            if $inner && $inner->isa('B::CV');
    }

    return unless $op->flags & B::OPf_KIDS;
    for ( my $kid = $op->first; ${$kid}; $kid = $kid->sibling ) {
        _scan_op( $kid, $cv, $label, $file, $seen, $offenders );
    }
    return;
}
