package org.micro23.micropandora.tv32;

public class LyricPagesTest {
  private static final int[][] EMPTY = new int[0][];
  private static LyricPages plan(int width) {
    return new LyricPages(width,s -> s.length()*10,s -> s.length()*8);
  }
  private static void check(boolean ok, String message) {
    if (!ok) throw new AssertionError(message);
  }

  public static void main(String[] args) {
    LyricPages p = plan(175);
    p.add(2000,2400,0,"Hold",EMPTY,-1);
    p.add(2400,2800,0,"on",EMPTY,-1);
    p.add(2800,5000,0,"for one more beat",EMPTY,-1);
    p.add(5000,9000,0,"",EMPTY,-1);
    p.add(9000,Integer.MAX_VALUE,0,"Back again",EMPTY,10100);
    p.finish();
    check(p.pages.size()==2 && p.pages.get(0).text.equals("Hold on for one more beat"),"rapid run");
    check(p.maxRows==2 && p.pages.get(0).end==5000,"stop at blank");
    check(p.indexAt(9000)==1 && p.pages.get(1).end==10100,"explicit end");
    check(p.indexAt(2499)==0 && p.indexAt(1999)==-1,"seek");

    LyricPages q = plan(160);
    String phrase = "Take one step, bring it home";
    q.add(0,5000,0,phrase,EMPTY,-1);
    q.finish();
    check(q.pages.get(0).display.equals("Take one step,\nbring it home"),"breath");

    LyricPages r = plan(300);
    String verse = "one two three four five six, seven eight nine ten eleven twelve";
    r.add(1000,8000,0,verse,new int[][]{{5250,verse.indexOf("seven")}},-1);
    r.finish();
    check(r.pages.size()==2 && r.indexAt(5249)==0 && r.indexAt(5250)==1,"recorded turn");
    check((r.pages.get(0).text+" "+r.pages.get(1).text).equals(verse),"all words");

    LyricPages s = plan(70);
    String unspaced = "風が吹く夜の空🌙静かな海の歌を聴いて";
    s.add(1000,4100,0,unspaced,EMPTY,-1);
    s.finish();
    StringBuilder rebuilt = new StringBuilder();
    for (LyricPages.Page page : s.pages) {
      rebuilt.append(page.text);
      check(page.end > page.start,"positive interval");
      String[] lines = page.display.split("\n");
      check(lines.length<=2,"row count");
      for (String line : lines) {
        check(line.length()<=7 && !Character.isHighSurrogate(line.charAt(line.length()-1)),"cluster bounds");
      }
    }
    check(rebuilt.toString().equals(unspaced),"no lost text");
  }
}
