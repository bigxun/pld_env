package Kemu::Parser;

# ====================================================================================
# Module Name: Kemu::Parser
# Description: Semantic parsing engine. Parses underscore-separated long strings (e.g., full_pcieep_eth10g) into specific project semantics.
# Implementation Logic:
#   1. Uses dynamic regex registry ($TARGET_REGISTRY) to capture all validation targets and their attributes (Mode/Attr).
#   2. Extracts and preserves all runtime parameters passable to software drivers (e.g., fclk, uBaud).
#   3. Ignores project prefixes or invalid fields without strict format declarations, providing maximum input tolerance.
# ====================================================================================

use strict;
use warnings;
use Kemu::Message;

# ==============================================================================
# [SAFE MODIFICATION ZONE START]
# Add new peripheral regex dictionaries here. Modification principles:
# 1. Variable names must start with $, end with English semicolon ;
# 2. Each Key-Value pair in the hash must be separated by comma ,
# 3. qr//i is a regular expression, content in parentheses is captured as attribute (mode).
# ==============================================================================
my $TARGET_REGISTRY = {
    pcie     => qr/^pcie(ep|rc)?$/i,
    ethernet => qr/^eth(ernet|1g|10g|100g)?$/i,
    mipi     => qr/^mipi(csi2?|dsi)?$/i,
    uart     => qr/^uart$/i,
    usb      => qr/^usb(host|dev)?$/i,
};
# ==============================================================================
# [SAFE MODIFICATION ZONE END]
# ==============================================================================

sub new {
    my ($class) = @_;
    my $self = {
        config => {
            targets    => [],       # Hardware-bound systems (e.g., pcie, mipi)
            runtime    => {}        # Dynamic runtime parameters (e.g., baud, fclk)
        }
    };
    return bless $self, $class;
}

sub parse {
    my ($self, $cfg_str, $opts) = @_;
    return unless $cfg_str;
    my $verbose = $opts->{verbose};

    print_info("[Parser] Semantic Analysis: $cfg_str") if $verbose;
    my @parts = split(/_/, $cfg_str);

    while (@parts) {
        my $p = shift @parts;

        if ($self->_parse_runtime_param($p, \@parts, $verbose)) {
            next;
        }

        if ($self->_parse_target($p, $verbose, \@parts)) {
            next;
        }
    }

    return $self->{config};
}

sub _parse_runtime_param {
    my ($self, $p, $parts_ref, $verbose) = @_;
    
    if ($p =~ /^uBaud$/i && @$parts_ref) {
        $self->{config}->{runtime}->{baud} = shift @$parts_ref;
        print_info("  [Match] Runtime Baud: $self->{config}->{runtime}->{baud}") if $verbose;
        return 1;
    }
    if ($p =~ /^uBaud(\d+)$/i) {
        $self->{config}->{runtime}->{baud} = $1;
        print_info("  [Match] Runtime Baud: $1") if $verbose;
        return 1;
    }
    if ($p =~ /^fclk$/i && @$parts_ref) {
        $self->{config}->{runtime}->{fclk} = shift @$parts_ref;
        print_info("  [Match] Runtime FCLK: $self->{config}->{runtime}->{fclk}") if $verbose;
        return 1;
    }
    
    return 0;
}

sub _parse_target {
    my ($self, $p, $verbose, $parts_ref) = @_;
    
    foreach my $target_name (keys %$TARGET_REGISTRY) {
        my $regex = $TARGET_REGISTRY->{$target_name};
        if ($p =~ $regex) {
            my $mode = $1;
            
            # If no mode found in the token itself (e.g. 'pcie' instead of 'pcieep'),
            # look ahead to the next token (e.g. 'gen5', 'dev', 'host').
            if (!$mode && @$parts_ref) {
                my $next_p = $parts_ref->[0];
                if ($next_p =~ /^(ep|rc|gen5|gen6|dev|host|csi2?|dsi)$/i) {
                    $mode = shift @$parts_ref;
                }
            }
            
            push @{$self->{config}->{targets}}, $target_name;
            $self->{config}->{runtime}->{"${target_name}_mode"} = lc($mode) if $mode;
            print_info("  [Match] Target: $target_name (Attr: " . ($mode || "default") . ")") if $verbose;
            return 1;
        }
    }
    
    return 0;
}

1;
