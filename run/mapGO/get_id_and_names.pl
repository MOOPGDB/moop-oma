#!/usr/bin/perl
use strict;
use warnings;

my $obo = shift;

open GO, $obo or die "cant open go.obo: $obo\n";
my ($id, $name, $def, $namespace);
while (my $line = <GO>){
  chomp $line;
  #[Term]
  #id: GO:0000001
  #name: mitochondrion inheritance
  #namespace: biological_process
  #def: "The distribution of mitochondria, including the mitochondrial genome, into daughter cells after mitosis or meiosis, mediated by interactions between mitochondria and the cytoskeleton." [GOC:mcc, PMID:10873824, PMID:11389764]
  #synonym: "mitochondrial inheritance" EXACT []
  #is_a: GO:0048308 ! organelle inheritance
  #is_a: GO:0048311 ! mitochondrion distribution
  if ($line =~ /\[Term\]/){
	  my @altids;
    $line = <GO>;
    if ($line =~ /id:\s+(.+)/){
      $id = $1;
      $line = <GO>;
    }
    if ($line =~ /name:\s+(.+)/){
      $name = $1;
      $line = <GO>;
    }
    if($line =~ /namespace:\s+(.+)/){
      $namespace = $1;
      $line = <GO>;
    }
    while($line =~ /alt_id:\s+(.+)/){
      my $altid = $1;
			push @altids, $altid;
      $line = <GO>;
    }
    if($line =~ /def:\s+(.+)/){
      $def = $1;
      print join("\t",$id,$name,$def,$namespace), "\n";
			if (@altids > 0){
        foreach my $altid (@altids){
          print join("\t",$altid,$name,$def,$namespace), "\n";
				}
			}
      ($id, $name, $def, $namespace) = ('','','','');
    }
  }
}
