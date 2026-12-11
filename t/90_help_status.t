use strict;
use warnings;
use Test::More;

for my $opt ('-h', '--help') {
    my $out = qx{"$^X" -Ilib script/ansifold $opt};
    is $? >> 8, 0, "status 0: ansifold $opt";
}

done_testing;
