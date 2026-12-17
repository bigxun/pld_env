package Kemu::Gen;

use strict;
use warnings;
use utf8;
use File::Spec;
use File::Path qw(make_path);
use Kemu::Message qw(print_info print_warn fatal_error msg);

sub new {
    my ($class) = @_;
    return bless {}, $class;
}

sub parse_dir_tree {
    my ($self_or_file, $maybe_file) = @_;
    my $file = ref($self_or_file) ? $maybe_file : $self_or_file;
    open(my $fh, '<:utf8', $file) or die "Cannot open $file: $!";
    my @lines = <$fh>;
    close($fh);

    my @entries;
    my @stack;   # Path stack to track current level

    foreach my $line (@lines) {
        chomp $line;
        next if $line =~ /^\s*$/;       # Skip empty lines
        next if $line =~ /^\s*\.\s*$/;  # Skip root node '.'

        # Match ├── name or └── name
        if ($line =~ /(\x{251C}|\x{2514})\x{2500}\x{2500}\s+(.+)$/) {
            my $before = $`;
            my $name   = $2;

            # Calculate depth: 1 level per 4 indentation characters (supports mixed pipe/space)
            my $depth = int(length($before) / 4) + 1;

            # Strip trailing comments (descriptions after Chinese ':', English ':', or '#')
            my $comment = '';
            if ($name =~ s/[：:#]\s*(.+)$//) {
                $comment = $1;
            }
            $name =~ s/\s+$//;

            # Skip pure description lines (starting with CJK characters without path symbols)
            next if $name eq '';
            next if $name =~ /^[\x{4e00}-\x{9fff}]/ && $name !~ /\//;

            # Determine type: ends with '/' implies directory
            my $type = ($name =~ s/\/$//) ? 'dir' : 'file';

            # Shrink stack to current depth-1 (pop same or deeper nodes)
            while (@stack >= $depth) { pop @stack; }

            # Build complete relative path
            my $full_path = join('/', (@stack, $name));
            push @entries, {
                path    => $full_path,
                type    => $type,
                depth   => $depth,
                comment => $comment
            };
            push @stack, $name;
        }
    }
    return \@entries;
}

sub resolve_leaf_types {
    my ($self_or_entries, $maybe_entries) = @_;
    my $entries = ref($self_or_entries) eq 'ARRAY' ? $self_or_entries : $maybe_entries;

    my %is_parent;
    foreach my $e (@$entries) {
        my $p = $e->{path};
        while ($p =~ s|/[^/]+$||) {
            $is_parent{$p} = 1;
        }
    }

    foreach my $e (@$entries) {
        if ($e->{type} eq 'file' && $is_parent{$e->{path}}) {
            $e->{type} = 'dir';
        }
        # Leaf nodes without extension are considered directories (e.g., ice, ixcom, compile, run, kemu)
        if ($e->{type} eq 'file' && $e->{path} !~ /\.[a-zA-Z0-9]+$/) {
            $e->{type} = 'dir';
        }
    }

    return $entries;
}

sub run {
    my ($self, $opts) = @_;
    my $tree_file = $opts->{dir_tree} || 'dir_tree.md';

    if (!-f $tree_file) {
        fatal_error(msg(
            "Tree file not found: $tree_file",
            "Directory tree file does not exist: $tree_file"
        ));
    }

    my $entries = $self->parse_dir_tree($tree_file);
    $self->resolve_leaf_types($entries);

    my $created_dirs  = 0;
    my $created_files = 0;
    my $skipped       = 0;

    my $target_base = $opts->{target} || '.';

    for my $e (@$entries) {
        my $full = File::Spec->catfile($target_base, $e->{path});

        if ($opts->{verbose} || $opts->{dry_run}) {
            my $type_label = $e->{type} eq 'dir' ? 'DIR ' : 'FILE';
            my $comment_str = $e->{comment} ? "  # $e->{comment}" : '';
            print_info("[$type_label] $e->{path}$comment_str");
        }

        next if $opts->{dry_run};

        if ($e->{type} eq 'dir') {
            if (-d $full) {
                $skipped++;
                print_info("[SKIP] $e->{path} (already exists)") if $opts->{verbose};
            } else {
                eval { make_path($full) };
                if ($@) {
                    warn "Cannot create dir $full: $@";
                } else {
                    $created_dirs++;
                }
            }
        } else {
            if (-e $full && !$opts->{force}) {
                $skipped++;
                print_info("[SKIP] $e->{path} (already exists, use --force to overwrite)") if $opts->{verbose};
            } else {
                # Ensure parent directory exists (recursive creation)
                my ($parent) = $full =~ m|^(.*)/[^/]+$|;
                eval { make_path($parent) } if $parent && !-d $parent;
                # Create placeholder file
                open(my $fh2, '>', $full) or warn "Cannot create file $full: $!";
                if ($fh2) {
                    my $comment = $e->{comment} || '';
                    print $fh2 "# $e->{path}\n";
                    print $fh2 "# $comment\n" if $comment;
                    close($fh2);
                }
                $created_files++;
            }
        }
    }

    if ($opts->{dry_run}) {
        my $total = scalar(@$entries);
        print_info(msg(
            "[Dry-Run] Would create $total entries (directories + files).",
            "[Preview] Will create $total entries (directories + files)."
        ));
    } else {
        print_info(msg(
            "[Done] Created $created_dirs dir(s), $created_files file(s), skipped $skipped existing.",
            "[Done] Created $created_dirs directories, $created_files files, skipped $skipped existing entries."
        ));
    }

    return 0;
}

1;
