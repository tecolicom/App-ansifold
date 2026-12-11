package App::ansifold;
our $VERSION = "1.43";

use v5.26;
use warnings;

use open IO => 'utf8', ':std';
use Encode;

use Pod::Usage;
use List::Util qw(min);
use Hash::Util qw(lock_keys);
use Text::ANSI::Fold qw(:constants ansi_unfold);
use Text::ANSI::Fold::Util qw(ansi_width); {
    Text::ANSI::Fold->configure(expand => 1);
}
use Unicode::EastAsianWidth;
use Data::Dumper;

use Exporter 'import';
our @EXPORT_OK = qw(ansifold ansiexpand ansicolrm ansicut);

our $DEFAULT_WIDTH    //= 72;
our $DEFAULT_SEPARATE //= "\n";
our $DEFAULT_EXPAND   //= 0;
our $DEFAULT_COLRM    //= 0;
our $DEFAULT_CUT      //= 0;
our $DEFAULT_SPLITWIDE;

sub ansifold {
    __PACKAGE__->new->perform(@_);
}

sub ansiexpand {
    local $DEFAULT_WIDTH  = -1;
    local $DEFAULT_EXPAND = -1;
    ansifold(@_);
}

sub ansicolrm {
    local $DEFAULT_SEPARATE = "";
    local $DEFAULT_COLRM    = 1;
    ansifold(@_);
}

sub ansicut {
    local $DEFAULT_SEPARATE = "";
    ansifold(@_);
}

use Getopt::EX::Hashed 'has'; {

    Getopt::EX::Hashed->configure(DEFAULT => [ is => 'rw' ]);

    has width     => ' w =s@ ' , default => [];
    has boundary  => '   =s  ' , default => 'none';
    has padding   => '   :s  ' , action => sub {
	$_->padding = 1;
	$_->padchar = $_[1] if $_[1] ne '';
    };
    has padchar    => '   =s  ' ;
    has trim       => '   !   ' ;
    has prefix     => '   =s  ' ;
    has autoindent => '   =s  ' ;
    has keepindent => '   :s  ' ;  # '' or all: the whole match, group: captures, named: named captures
    has no_keepindent => '' , action => sub { $_->keepindent = undef };
    has indentchar => '   =s  ' , default => ' ';
    has ambiguous  => '   =s  ' ;
    has paragraph  => ' p +   ' , default => 0;
    has refill     => ' r +   ' , default => 0;
    has separate   => '   =s  ' , default => sub { $DEFAULT_SEPARATE };
    has linebreak  => '   =s  ' , alias   => 'lb';
    has runin      => '   =i  ' , min => 0, default => 4;
    has runout     => '   =i  ' , min => 0, default => 4;
    has runlen     => '   =i  ' , min => 0;
    has margin     => '   =i  ' , min => 0;
    has nonewline  => ' n     ' ;
    has splitwide  => '   :s  ' , default => $DEFAULT_SPLITWIDE;
    has lefthalf   => '   =s  ' , default => "\N{LEFT HALF BLACK CIRCLE}";
    has righthalf  => '   =s  ' , default => "\N{RIGHT HALF BLACK CIRCLE}";
    has smart      => ' s !   ' ;
    has crmode     => '   !   ' ;

    has '+crmode' => sub {
	$_->{$_[0]} = $_[1];
	$_->separate = "\r" if $_[1];
    };
    has expand     => ' x :-1 ' , default => sub { $DEFAULT_EXPAND };
    has tabstop    => '   =i  ' , min => 1;
    has tabhead    => '   =s  ' ;
    has tabspace   => '   =s  ' ;
    has tabstyle   => '   =s  ' ;
    has discard    => '   =s@ ' , default => [];
    has colrm      => '       ' , default => sub { $DEFAULT_COLRM };
    has cut        => ' c =s  ' ;
    has debug      => ' d     ' ;
    has help       => ' h     ' ;
    has version    => ' v     ' ;

    has '+boundary'  => any => [ qw(none word space) ];
    has '+ambiguous' => any => [ qw(wide narrow) ] ;

    has '+help' => sub {
	pod2usage
	    -exitval  => 0,
	    -verbose  => 99,
	    -sections => [ qw(SYNOPSIS VERSION) ];
    };

    has '+version' => sub {
	print "Version: $VERSION\n";
	exit;
    };

    has '+nonewline' => sub {
	$_->separate = "";
    };

    has '+linebreak' =>
	default => LINEBREAK_NONE,
	action => sub {
	    my($name, $value) = @_;
	    $_->$name = do {
		local $_ = $value;
		my $v = LINEBREAK_NONE;
		$v   |= LINEBREAK_ALL    if /all/i;
		$v   |= LINEBREAK_RUNIN  if /runin/i;
		$v   |= LINEBREAK_RUNOUT if /runout/i;
		$v;
	    };
	};

    ### --runlen
    has '+runlen' => sub {
	$_->runin = $_->runout = $_[1];
    };
    # for backward compatibility, would be deplicated
    has run => '=i';
    has '+run' => sub {
	$_->runin = $_->runout = $_[1];
    };

    has '+smart' => sub {
	my $smart = $_->{$_[0]} = $_[1];
	($_->boundary, $_->linebreak, $_->trim) = do {
	    if ($smart) {
		('word', LINEBREAK_ALL, 1);
	    } else {
		('none', LINEBREAK_NONE, 0);
	    }
	};
    };

    # internal use
    has width_index => default => [];
    has indent_pat => ;
    has min_width => ;

} no Getopt::EX::Hashed;

sub perform {
    my $app = shift;
    local @ARGV = @_;
    $app->options->params->doit;
    return 0;
}

sub options {
    my $app = shift;

    for (@ARGV) {
	$_ = decode 'utf8', $_ unless utf8::is_utf8($_);
    }

    use Getopt::EX::Long qw(:DEFAULT ExConfigure Configure);
    ExConfigure BASECLASS => [ __PACKAGE__, 'Getopt::EX' ];
    Configure "bundling";
    $app->getopt || pod2usage();

    ## --colrm
    if ($app->colrm) {
	my @params;
	while (@ARGV > 0 and $ARGV[0] =~ /^\d+$/) {
	    push @params, shift @ARGV;
	}
	@{$app->width} = colrm_to_width(@params);
    }
    ## --cut
    elsif ($app->cut) {
	@{$app->width} = cut_to_width($app->cut);
    }

    if ($app->expand > 0) {
	$app->tabstop = $app->expand;
    }

    $app->separate //= $DEFAULT_SEPARATE;

    use charnames ':loose';
    for (@{$app}{qw(tabhead tabspace)}) {
	defined && length > 1 or next;
	$_ = charnames::string_vianame($_) || die "$_: invalid name\n";
    }

    if (my $indent = $app->autoindent) {
	if (($app->keepindent // '') eq 'named') {
	    # only named groups capture, so plain parentheses just group
	    $indent = "(?n)$indent";
	}
	$app->indent_pat = qr/$indent/;
    }

    if (defined (my $char = $app->splitwide)) {
	$app->splitwide = 1;
	if (my @half = halves($char)) {
	    ($app->lefthalf, $app->righthalf) = @half;
	}
    }

    return $app;
}

sub params {
    my $app = shift;

    use Getopt::EX::Numbers;
    my $numbers = Getopt::EX::Numbers->new;

    my @width = do {
	map {
	    if    (/^$/)      { 0  }			# empty
	    elsif (/^-?\d+$/) { $_ }			# number
	    elsif (/^(-?[-\d:]+) (?:\{(\d+)\})? $/x) {	# a:b:c:d{e}
		($numbers->parse($1)->sequence) x ($2 // 1);
	    }
	    elsif (/^=(.*)/) {
		require Getopt::EX::RPN;
		int Getopt::EX::RPN::rpn_calc(terminal_width(), $1);
	    }
	    else { die "$_: width format error.\n" }
	}
	map { split /,/, $_, -1 }
	@{$app->width};
    };

    $app->width = do {
	if    (@width == 0) { $DEFAULT_WIDTH }
	elsif (@width == 1) { $width[0] }
	else {
	    my @map = map [ abs $_ => $_ >= 0 ], @width;
	    $map[-1] = [ $width[-1] => $width[-1] ];
	    @width = map $_->[0], @map;
	    $app->width_index = [ grep { $map[$_][1] != 0 } keys @map ];
	    \@width;
	}
    };

    $app->min_width = ref $app->width ? min @{$app->width} : $app->width;

    return $app;
}

# The prefix of the continuation lines from the string that --autoindent
# matched: spaces of the same width, the string itself (--keepindent),
# or the string with everything outside the capture groups blanked
# (--keepindent=group, =named).  $spans are the [start, end] offsets of
# the groups in $matched.
sub indent_prefix {
    my($app, $matched, $spans) = @_;
    my $keep = $app->keepindent;
    return $app->indentchar x ansi_width($matched) if not defined $keep;
    return $matched if $keep eq '' or $keep eq 'all';
    $keep eq 'group' or $keep eq 'named'
	or die "$keep: unknown --keepindent value (all, group or named)\n";
    my $mask = '0' x length $matched;
    substr($mask, $_->[0], $_->[1] - $_->[0]) = '1' x ($_->[1] - $_->[0]) for @$spans;
    my $prefix = '';
    while ($mask =~ /\G(0+|1+)/g) {
	my $part = substr $matched, $-[0], $+[0] - $-[0];
	$prefix .= $1 =~ /1/ ? $part : $app->indentchar x ansi_width($part);
    }
    $prefix;
}

sub doit {
    my $app = shift;

    my $fold = Text::ANSI::Fold->new(
	map  { $_ => $app->$_ }
	grep { defined $app->$_ }
	qw(width boundary padding trim padchar prefix ambiguous
	   margin linebreak runin runout
	   splitwide lefthalf righthalf
	   expand tabstyle tabstop tabhead tabspace discard)
    );

    my $separator = eval sprintf(qq["%s"], $app->separate) // do {
	warn $@ =~ s/ at .*//r;
	$DEFAULT_SEPARATE;
    };

    my @index = @{$app->width_index};

    local $/ = "\n\n" if $app->refill;
    while (<>) {
	if (not $app->padding and s/\A(\n+)//) {
	    print $1;
	    next if length == 0;
	}
	# chomp() does not remove single "\n" when $/ is "\n\n"
	my $chomped = s/(\R+)\z// ? $1 : '';
	my $eol = $chomped =~ /\r/ ? "\r\n" : "\n";
	fill_paragraph() if $app->refill;
	fill_cr() if $app->crmode;
	if ($app->{indent_pat} && /^$app->{indent_pat}/p) {
	    my $matched = ${^MATCH};
	    # an indent which leaves no room for the text is given up,
	    # and the line is folded without it
	    if (ansi_width($matched) >= $app->min_width) {
		$fold->configure(prefix => '');
	    } else {
		my @spans = map { [ $-[$_], $+[$_] ] } grep { defined $-[$_] } 1 .. $#-;
		$fold->configure(prefix => $app->indent_prefix($matched, \@spans));
	    }
	}
	my @chops = $fold->text($_)->chops;
	if (ref $app->width eq 'ARRAY') {
	    while (my($i, $w) = each @{$app->width}) {
		$w = 0 if not $app->padding or $w < 0;
		$chops[$i] //= ' ' x $w;
	    }
	}
	if (@index > 0) {
	    @chops = grep { defined } @chops[@index];
	}
	# the text has newlines if it has paragraphs divided by white space
	/\R\z/ or $_ .= $separator for @chops[0 .. $#chops - 1];
	print @chops;
	print $chomped if $chomped;
	print $eol x $app->paragraph if $app->paragraph > 0;
    }

    return $app;
}

# These properties are used by App::mdee
# utf8::Hangul is Script_Extensions, which takes CJK punctuation as well
sub InConcatScript {
    return <<"END";
+App::ansifold::InFullwidth
-utf8::Script=Hangul
END
}

sub InFullwidthPunctuation {
    return <<"END";
+App::ansifold::InFullwidth
&utf8::Punctuation
END
}

sub fill_paragraph {
    $_ = ansi_unfold($_);
}

sub fill_cr {
    $_ = ansi_unfold($_, newline => qr{\r});
}

sub terminal_width {
    use Term::ReadKey;
    my $default = 80;
    my @size;
    if (open my $tty, ">", "/dev/tty") {
	# Term::ReadKey 2.31 on macOS 10.15 has a bug in argument handling
	# and the latest version 2.38 fails to install.
	# This code should work on both versions.
	@size = GetTerminalSize $tty, $tty;
    }
    $size[0] or $default;
}

##
## Characters for the left and right half of a split wide character:
## one or two characters, or unicode names separated by a comma.
## Return nothing for an empty value.
##
sub halves {
    my $value = shift;
    return if $value eq '';
    my @half = $value =~ /\A\X{1,2}\z/ ? $value =~ /\X/g : split /,/, $value, 2;
    use charnames ':loose';
    for (@half) {
	/\A\X\z/ and next;
	$_ = charnames::string_vianame($_) || die "$_: invalid name\n";
    }
    ($half[0], $half[1] // $half[0]);
}

sub colrm_to_width {
    my @width;
    my $pos = 0;
    while (my($start, $end) = splice @_, 0, 2) {
	$pos < $start or die "$start: invalid arg\n";
	$start--;
	push @width,
	    $start - $pos,
	    defined $end ? $start - $end : '';
	$pos = $end // last;
    }
    push @width, -1 if @width == 0 or $width[-1] ne '';
    join ',', @width;
}

sub cut_to_width {
    my $list = shift;
    my @params = split /[\s,]+/, $list;
    my @width;
    my $pos = 1;
    for (@params) {
	next if $_ eq '';
	my($start, $end) =
	    /^(\d+)$/       ? ( $1,   $1 ) :
	    /^-(\d+)/       ? ( $pos, $1 ) :
	    /^(\d+)-$/      ? ( $1,   -1 ) :
	    /^(\d+)-(\d+)$/ ? ( $1,   $2 ) : die "$list: format error";
	$pos <= $start or die "$start: invalid arg\n";
	if ($start > $pos) {
	    push @width, $pos - $start;
	}
	if ($end < 0) {
	    push @width, -1;
	    last;
	} else {
	    push @width, $end - $start + 1;
	}
	$pos = $end + 1;
    }
    push @width, 0 if $width[-1] != -1;
    join ',', @width;
}

1;

__END__

=encoding utf-8

=head1 NAME

App::ansifold - fold command handling ANSI terminal sequences

=head1 AUTHOR

Kazumasa Utashiro

=head1 LICENSE

Copyright ©︎ 2018- Kazumasa Utashiro

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut
