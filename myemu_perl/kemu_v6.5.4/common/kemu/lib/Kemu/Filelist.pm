package Kemu::Filelist;

use strict;
use warnings;
use File::Basename;
use File::Spec;
use File::Path qw(make_path);
use Cwd 'abs_path';
use Kemu::Message;

sub process {
    my ($class, $opts, $in_file, $out_file, $log_file) = @_;

    my %REPLACE_MAP;
    my @REGEX_REPLACE_LIST;
    my @DELETE_LIST;
    my @REGEX_DELETE_LIST;
    my %CUSTOM_EMPTY_MAP;

    my %hit_stats = (
        delete_list => {},
        regex_delete_list => {},
        replace_map => {},
        regex_map => {}
    );

    if ($opts->{empty_map}) {
        foreach my $pair (split(/,/, $opts->{empty_map})) {
            if ($pair =~ /^\s*([^=]+?)\s*=\s*(.*?)\s*$/) {
                my ($k, $v) = ($1, $2);
                $k =~ s/^['"]+|['"]+$//g;
                $v =~ s/^['"]+|['"]+$//g;
                $k =~ s/\.empty\.(v|sv)$//i;
                $CUSTOM_EMPTY_MAP{$k} = $v;
            }
        }
    }

    if ($opts->{delete_list}) {
        push @DELETE_LIST, map { s/^\s+|\s+$//g; $_ } split(/,/, $opts->{delete_list});
    }

    if ($opts->{regex_delete_list}) {
        push @REGEX_DELETE_LIST, map { s/^\s+|\s+$//g; $_ } split(/,/, $opts->{regex_delete_list});
    }

    if ($opts->{replace_map}) {
        foreach my $pair (split(/,/, $opts->{replace_map})) {
            if ($pair =~ /^\s*([^=]+?)\s*=\s*(.*?)\s*$/) {
                $REPLACE_MAP{$1} = $2;
            }
        }
    }

    if ($opts->{regex_map}) {
        foreach my $pair (split(/,/, $opts->{regex_map})) {
            if ($pair =~ /^\s*([^=]+?)\s*=\s*(.*?)\s*$/) {
                push @REGEX_REPLACE_LIST, { original_pattern => $1, pattern => qr/$1/i, replacement => $2 };
            }
        }
    }

    open(my $in_fh, '<', $in_file) or print_fatal("Cannot open $in_file: $!");
    open(my $out_fh, '>', $out_file) or print_fatal("Cannot open $out_file: $!");
    open(my $log_fh, '>', $log_file) or print_fatal("Cannot open log file $log_file: $!");
    
    print $log_fh "Processing filelist: $in_file ...\n";

    my @deleted_files;
    my @replaced_files;
    my @all_lines = <$in_fh>;
    chomp @all_lines;

    my %empty_subsys_map;
    foreach my $line (@all_lines) {
        next if $line =~ /^\s*$/ || $line =~ /^\/\// || $line =~ /^#/;
        my $clean = $line;
        $clean =~ s/^\s+|\s+$//g;
        $clean =~ s/\$\(([^)]+)\)/$ENV{$1} || ""/eg;
        $clean =~ s/\$\{([^}]+)\}/$ENV{$1} || ""/eg;

        if ($clean =~ /[\._](empty|stub)\.(?:v|sv)(?:[^\w.-]|$)/i) {
            my $path_only = $clean;
            $path_only =~ s/^(?:-[vVfF]\s+|\+incdir\+)//i;
            $path_only =~ s/\s.*$//;
            my $base = File::Basename::basename($path_only);
            if ($base =~ /([a-zA-Z0-9_-]+)[\._](empty|stub)\.(?:v|sv)/i) {
                $empty_subsys_map{$1} = 1;
                print $log_fh "[+] Pre-scan detected empty module: $1 ($clean)\n";
            }
        }
    }

    foreach my $line (@all_lines) {
        if ($line =~ /^\s*$/) {
            print $out_fh "$line\n";
            next;
        }

        my $clean_line = $line;
        $clean_line =~ s/^\s+|\s+$//g;

        if ($clean_line =~ /^\/\// || $clean_line =~ /^#/) {
            print $out_fh "$line\n";
            next;
        }
        
        my $file_path = $clean_line;
        $file_path =~ s/\$\(([^)]+)\)/$ENV{$1} || ""/eg;
        $file_path =~ s/\$\{([^}]+)\}/$ENV{$1} || ""/eg;

        if (keys %empty_subsys_map > 0) {
            my $is_skipped_submodule = 0;
            foreach my $empty_name (keys %empty_subsys_map) {
                if ($file_path !~ /[\._](empty|stub)\.(?:v|sv)(?:[^\w.-]|$)/i) {
                    my $target_dir_str = $empty_name;
                    if (exists $CUSTOM_EMPTY_MAP{$empty_name}) {
                        $target_dir_str = $CUSTOM_EMPTY_MAP{$empty_name};
                    } else {
                        my $matched = 0;
                        foreach my $k (keys %CUSTOM_EMPTY_MAP) {
                            my $clean_empty = $empty_name; $clean_empty =~ s/_pwr//g;
                            my $clean_k = $k; $clean_k =~ s/_pwr//g;
                            if ($clean_empty eq $clean_k || $empty_name =~ /\Q$k\E/i || $k =~ /\Q$empty_name\E/i) {
                                $target_dir_str = $CUSTOM_EMPTY_MAP{$k};
                                $matched = 1; last;
                            }
                        }
                        if (!$matched && $empty_name eq 'mcu_subsys_top_pwr_wrap') {
                            $target_dir_str = 'mcu_sys';
                        }
                    }
                    
                    my @target_dirs = split(/[:|]/, $target_dir_str);
                    my $target_regex = join('|', map { quotemeta($_) } @target_dirs);
                    
                    if ($file_path =~ /(?:^|[^a-zA-Z0-9_])(?:${target_regex})\//i) {
                        print $log_fh "[-] Deleting bypassed submodule filelist for '$empty_name': $file_path\n";
                        push @deleted_files, $file_path;
                        $is_skipped_submodule = 1;
                        last;
                    }
                }
            }
            next if $is_skipped_submodule;
        }

        my $should_delete = 0;
        foreach my $del (@DELETE_LIST) {
            if ($file_path =~ /\Q$del\E/) {
                $hit_stats{delete_list}{$del}++;
                $should_delete = 1; last;
            }
        }
        if (!$should_delete) {
            foreach my $regex_del (@REGEX_DELETE_LIST) {
                if ($file_path =~ /$regex_del/i) {
                    $hit_stats{regex_delete_list}{$regex_del}++;
                    $should_delete = 1; last;
                }
            }
        }
        if ($should_delete) {
            print $log_fh "[-] Deleting matched file: $file_path\n";
            push @deleted_files, $file_path;
            next; 
        }

        my $replaced = 0;
        foreach my $old (keys %REPLACE_MAP) {
            if ($file_path =~ /\Q$old\E/) {
                $hit_stats{replace_map}{$old}++;
                my $new_file = $REPLACE_MAP{$old};
                print $log_fh "[*] Replacing file: $file_path -> $new_file\n";
                push @replaced_files, "$file_path -> $new_file";
                $line =~ s/\Q$file_path\E/$new_file/;
                $file_path = $new_file;
                $replaced = 1; last;
            }
        }

        if (!$replaced) {
            foreach my $rule (@REGEX_REPLACE_LIST) {
                my $pattern = $rule->{pattern};
                my $replacement = $rule->{replacement};
                if (my @matches = ($file_path =~ /$pattern/)) {
                    $hit_stats{regex_map}{$rule->{original_pattern}}++;
                    my $new_file = $file_path;
                    $new_file =~ s/$pattern/
                        my $rep = $replacement;
                        $rep =~ s{\$(\d+)}{$matches[$1 - 1] \/\/ ''}eg;
                        $rep;
                    /e;
                    print $log_fh "[*] Regex Replacing file: $file_path -> $new_file\n";
                    push @replaced_files, "$file_path -> $new_file";
                    my $old_file_path = $clean_line;
                    $line =~ s/\Q$old_file_path\E/$new_file/; 
                    $file_path = $new_file;
                    $replaced = 1; last;
                }
            }
        }

        if (!$replaced && $clean_line ne $file_path) {
            $line =~ s/\Q$clean_line\E/$file_path/;
        }

        print $out_fh "$line\n";
    }

    close($in_fh);
    close($out_fh);
    close($log_fh);
    
    if (@deleted_files || @replaced_files) {
        print "  -> deal_sim_filelist native integration: ";
        print scalar(@deleted_files) . " deleted, " if @deleted_files;
        print scalar(@replaced_files) . " replaced" if @replaced_files;
        print "\n";
    }

    # Warn about un-hit filters
    my $fl_name = basename($in_file);
    foreach my $del (@DELETE_LIST) {
        if (!$hit_stats{delete_list}{$del}) {
            print "\033[33m[Warning] delete_list item '$del' did not match any files in $fl_name.\033[0m\n";
        }
    }
    foreach my $regex_del (@REGEX_DELETE_LIST) {
        if (!$hit_stats{regex_delete_list}{$regex_del}) {
            print "\033[33m[Warning] regex_delete_list pattern '$regex_del' did not match any files in $fl_name.\033[0m\n";
        }
    }
    foreach my $old (keys %REPLACE_MAP) {
        if (!$hit_stats{replace_map}{$old}) {
            print "\033[33m[Warning] replace_map item '$old' did not match any files in $fl_name.\033[0m\n";
        }
    }
    foreach my $rule (@REGEX_REPLACE_LIST) {
        if (!$hit_stats{regex_map}{$rule->{original_pattern}}) {
            print "\033[33m[Warning] regex_map pattern '$rule->{original_pattern}' did not match any files in $fl_name.\033[0m\n";
        }
    }
}

sub split_vhdl {
    my ($filelist_str, $comdir, $work_lib) = @_;
    my @fls = $filelist_str ? split(/,/, $filelist_str) : ();
    my %lib_lines;
    my %libs;

    foreach my $fl (@fls) {
        next unless -f $fl;
        open(my $in_fh, '<', $fl) or do {
            warn "[Filelist] Cannot read VHDL filelist: $fl\n";
            next;
        };
        while (my $line = <$in_fh>) {
            chomp $line;
            $line =~ s/^\s+//; $line =~ s/\s+$//;
            next if $line =~ /^$/ || $line =~ /^\/\// || $line =~ /^#/;

            my $lib = $work_lib;
            print_fatal("[Error] work_lib is missing when parsing filelist") unless $lib;
            # Match -work or -wokr (typo tolerance) followed by library name
            if ($line =~ /-(?:work|wokr)\s+([a-zA-Z0-9_]+)/i) {
                $lib = $1;
                $line =~ s/-(?:work|wokr)\s+[a-zA-Z0-9_]+//ig;
                $line =~ s/^\s+//; $line =~ s/\s+$//;
            }
            $libs{$lib} = 1;
            push @{$lib_lines{$lib}}, $line if $line ne '';
        }
        close($in_fh);
    }

    my @out_fls;
    foreach my $lib (sort keys %lib_lines) {
        my $out_fl = File::Spec->catfile($comdir, "$lib.f");
        open(my $out_fh, '>', $out_fl) or print_fatal("Cannot write $out_fl: $!");
        foreach my $line (@{$lib_lines{$lib}}) {
            print $out_fh "$line\n";
        }
        close($out_fh);
        push @out_fls, $out_fl;
    }

    return (\@out_fls, \%libs);
}

sub gen_valib {
    my ($libs_ref, $comdir, $work_lib, $single_work_dir) = @_;
    my %libs = $libs_ref ? %$libs_ref : ();
    
    my $target_work = $work_lib;
    print_fatal("[Error] work_lib is missing when parsing filelist") unless $target_work;
    
    # Ensure the work directory exists to avoid EDA tool warnings, EXCEPT for 'work'/'WORK'
    my $work_dir = File::Spec->catdir($comdir, $target_work);
    if (lc($target_work) ne 'work') {
        make_path($work_dir) unless -d $work_dir;
    }

    my $valib = File::Spec->catfile($comdir, 'va.lib');
    open(my $va_fh, '>', $valib) or print_fatal("Cannot write $valib: $!");
    foreach my $lib (sort keys %libs) {
        next if lc($lib) eq 'work' || lc($lib) eq 'dut' || lc($lib) eq 'tb';
        if ($single_work_dir) {
            print $va_fh "DEFINE $lib ./$target_work\n";
        } else {
            my $lib_dir = File::Spec->catdir($comdir, $lib);
            make_path($lib_dir) unless -d $lib_dir;
            
            print $va_fh "DEFINE $lib ./$lib\n";
        }
    }
    if ($target_work ne 'work' && !exists $libs{work}) {
        print $va_fh "DEFINE WORK $target_work\n";
    }
    my $lib_list = join(" ", sort grep { lc($_) ne 'work' && lc($_) ne 'dut' && lc($_) ne 'tb' } keys %libs);
    if ($lib_list) {
        print $va_fh "\n# Global reference libraries for parallel compilation\n";
        print $va_fh "set reflibs -refLib \"$lib_list \"\n";
        print $va_fh "set vaelabopts \$reflibs\n";
    }
    close($va_fh);
}

sub gen_libmaprc {
    my ($libs_ref, $comdir, $work_lib, $single_work_dir, $include_path) = @_;
    my %libs = $libs_ref ? %$libs_ref : ();
    
    my $target_work = $work_lib;
    
    my $libmaprc = File::Spec->catfile($comdir, 'libmap.rc');
    open(my $fh, '>', $libmaprc) or print_fatal("Cannot write $libmaprc: $!");
    my $base = "/tools/cadence/IXCOM/2508.142/share/packages/lib";
    print $fh "STD => $base/STD\n";
    print $fh "IEEE => $base/IEEE\n";
    print $fh "SYNOPSYS => $base/SYNOPSYS\n";
    print $fh "NCUTILS => $base/NCUTILS\n";
    print $fh "XMUTILS => $base/XMUTILS\n";
    print $fh "AXIS => $base/AXIS\n\n";

    if ($include_path) {
        foreach my $inc (split(/,/, $include_path)) {
            $inc =~ s/^\s+|\s+$//g;
            print $fh "include $inc\n" if $inc;
        }
        print $fh "\n";
    }

    print $fh "WORK => ./WORK\n\n";
    
    my %seen_libs = ( "WORK" => 1 );
    # Also add the target work if it's different from WORK
    if ($target_work && $target_work ne "WORK") {
        print $fh "$target_work => ./WORK/$target_work\n";
        $seen_libs{$target_work} = 1;
    }
    print $fh "\n";

    foreach my $lib (sort keys %libs) {
        if (!$seen_libs{$lib}) {
            if ($single_work_dir) {
                print $fh "$lib => ./WORK/$target_work\n";
            } else {
                print $fh "$lib => ./WORK/$lib\n";
            }
            $seen_libs{$lib} = 1;
        }
    }
    close($fh);
}

1;
