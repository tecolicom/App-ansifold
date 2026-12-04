use v5.14;
use warnings;
use utf8;

use Test::More;
use Text::ParseWords qw(shellwords);

use lib '.';
use t::Util;

##
## crmode - single line
##

test
    option => "--crmode -w80",
    stdin  => "hello\rworld\rtest\n",
    expect => "hello world test\n";

test
    option => "--crmode -w80",
    stdin  => "日本語\rテスト\rです\n",
    expect => "日本語テストです\n";

# mixed
test
    option => "--crmode -w80",
    stdin  => "hello\r世界\rtest\n",
    expect => "hello 世界 test\n";

##
## crmode - multiple lines
##

test
    option => "--crmode -w80",
    stdin  => "hello\rworld\nfoo\rbar\n",
    expect => "hello world\nfoo bar\n";

test
    option => "--crmode -w80",
    stdin  => "日本語\rテスト\n英語\rEnglish\n",
    expect => "日本語テスト\n英語 English\n";

# an empty line is left

test
    option => "--crmode -w80",
    stdin  => "aaa\rbbb\r\rccc\rddd\n",
    expect => "aaa bbb\r\rccc ddd\n";

test
    option => "--crmode -sw10",
    stdin  => "aaa bbb\rccc ddd\r\reee fff\rggg hhh\n",
    expect => "aaa bbb\rccc ddd\r\reee fff\rggg hhh\n";

##
## crmode with folding (output uses \r as separator)
##

test
    option => "--crmode -w20",
    stdin  => "hello\rworld\rthis\ris\ra\rtest\n",
    expect => "hello world this is \ra test\n";

test
    option => "--crmode -sw20",
    stdin  => "hello\rworld\rthis\ris\ra\rtest\n",
    expect => "hello world this is\ra test\n";

# Japanese - no trailing space
test
    option => "--crmode -w20",
    stdin  => "日本語\rテスト\r文字列\n",
    expect => "日本語テスト文字列\n";

##
## no cr - should pass through unchanged
##

test
    option => "--crmode -w80",
    stdin  => "hello world\n",
    expect => "hello world\n";

test
    option => "--crmode -w80",
    stdin  => "line1\nline2\nline3\n",
    expect => "line1\nline2\nline3\n";

##
## --no-crmode should not affect separator
##

test
    option => "--no-crmode -w5",
    stdin  => "hello world\n",
    expect => "hello\n worl\nd\n";

##
## Hangul should be joined with space (not concatenated)
##

test
    option => "--crmode -w80",
    stdin  => "한글\rテスト\r漢字\n",
    expect => "한글 テスト漢字\n";

test
    option => "--crmode -w80",
    stdin  => "안녕하세요\r세계\n",
    expect => "안녕하세요 세계\n";

##
## CJK punctuation is \p{Hangul} by Script_Extensions, but not Hangul
##

test
    option => "--crmode -w80",
    stdin  => "日本語の文章で\r「引用」が行頭に来る\n",
    expect => "日本語の文章で「引用」が行頭に来る\n";

test
    option => "--crmode -w80",
    stdin  => "한글\r「인용」\n",
    expect => "한글 「인용」\n";

test
    option => "--refill -w80",
    stdin  => "これは\n『二重』の\n〈括弧〉の例\n",
    expect => "これは『二重』の〈括弧〉の例\n";

##
## --refill with indent, sequences and lines of white space
##

test
    option => "--refill -w80",
    stdin  => "  日本語の\n  文章。\n  Perl\n",
    expect => "  日本語の文章。Perl\n";

test
    option => "--refill -w80",
    stdin  => "\e[1m文章。\e[m\nPerl\n",
    expect => "\e[1m文章。\e[mPerl\n";

test
    option => "--refill -w80",
    stdin  => "aaa\nbbb\n  \nccc\nddd\n \t\n\neee\nfff\n",
    expect => "aaa bbb\n  \nccc ddd\n \t\n\neee fff\n";

test
    option => "--refill -w80",
    stdin  => "aaa\nbbb\n\n  \nccc\nddd\n",
    expect => "aaa bbb\n\n  \nccc ddd\n";

test
    option => "--refill -w80",
    stdin  => "aaa\r\nbbb\r\n\r\nccc\r\nddd\r\n",
    expect => "aaa bbb\r\n\r\nccc ddd\r\n";

##
## Fullwidth numbers and symbols should be concatenated
##

test
    option => "--crmode -w80",
    stdin  => "テスト\r１２３\rです\n",
    expect => "テスト１２３です\n";

##
## Ambiguous characters (circles, arrows, etc.) are treated as narrow
##

test
    option => "--crmode -w80",
    stdin  => "テスト\r①②③\rです\n",
    expect => "テスト ①②③ です\n";

done_testing;
