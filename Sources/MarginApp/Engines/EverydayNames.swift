/// Names that are words of the language as well. A dictionary finds nothing wrong with them, so whoever looks for names has
/// to know them.
enum EverydayNames {
  /// What people go by alone: *paid by Grace on Monday*.
  static let given = words(
    """
    ace adam ahmet albert alexander alf allen alvin amanda amber amir amos andre angel angus anita april ariel arlene
    art ash aster august aurora autumn axel barbara barney bart barton basil bay bea becky ben benjamin benson betsy
    betty beverly bill billie billy blake blaze bob bobbie bobby bonnie bonny brad brandi brandon brandy bret brook
    bruce bruno bud buddy bunny buster candy carl carol carole carter cary casper cecilia celeste celia charity
    charles charley chase cherry chip christian christie chuck claire clara clare clarissa clark claude claudia
    claudio clay clem clementine cliff clover coleen colin connie constance cooper coral cris cristi cristina crystal
    curt curtis cy daisy dale dalton dan dana darin darrell darren darryl daryl dave david dawn dean deb dell devon
    dewey diana diane dick dieter dirk dixie dolly dominick don donna donne donnie dori dorian dory dot drew duke
    dustin dusty earl earnest ebony eddy eden eileen ellen elsa ernie ernst eva faith fay fern fletcher floria
    florian forrest frances francisco frank franklin fritz gale galen gay gene george gerry gil giles gill gilles
    ginger ginny glen glenn gordon grace graham grant gray greg gregge guido guy hal hank hans harmony harper harris
    harry hazel heath heather hector heidi hein helen helge henry herb holly honey hope horst hugh hui hunter ira
    irfan iris isabelle ivor ivy jack jacob jade jaime james jan janet jared jarl jarmo jasmine jasper jay jayesh
    jean jean-pierre jeannette jeannie jeany jeffery jenny jerald jerry jersey jess jesus jianyun jill jimmy jin jo
    jochen jock joe joel john johnny jon jonathan jones jong joon joseph josh joy jude jun june jussi kamel karen kay
    kees kelvin ken kenn kent kenton kerri kerry kieran kiki kim kimmo kirk kit kitty klaus knut knute kris kristen
    kuldip kurt kyung lana lance lar lars laurel lea lee leila leith len lenora leo leora lester lewis lila lily lin
    linda linder lisa liyuan liz liza lois loren lori lorraine lottie lou louie louis luis lynne lynnette maarten mac
    maddox madge mahesh mandy manny manolis manuel mara marc marcel marci marcia marco marcos marek margot marguerite
    maria marie marina mark marla marsh marsha marshal martin mary mason mat matt matti maureen max may mechael
    meehan melody mercy merry merton michel mickey mike miles milo misty moe molly monty moran morris murph myrick
    myron myrtle nanda naren narendra naresh nate ned nelly neville nick nils noemi nora norm norma norman ole olive
    olivier opal oscar paisley pam pamela parker pascal pat patience patrice patricia patricio patsy patty paul paula
    pearl peg penny perry pete peter petunia phil phill phoenix pia pierce pierre piet pilar piper polly poppy pratap
    precious presley pria prudence radek rafik rainer raj ram ramanan randy ranjit raven ravi ray rayan rees reiner
    rex rich richard rick rik rob robert robin rocky rod roderick roger romain roman ron ronni rose rosemary ross
    rosy rowan roy ruby rudolf russ russell rusty ruth sage sal sally sam sanche sandy sanford sanjib saqib scarlet
    scot sean sekar serdar shahid shakil shamim shari shaw sheila shel sherri sherry sjaak skip sky sonny spencer sri
    sriram stacey stan stanly stella stephe sterling steve steven sue summer sundar sunny suresh surya suzan suzanne
    svante sylvan tad tahsin tai takao tal tanaka tanner tanya tareq tarmi tate ted teresa terrance terri terry thad
    thomas thuan tim timo timothy toby tom tomas tommy tony tor torsten tracy tran travis trevor trey tripp troy
    tucker uri urs val valeria van vance vaughn vera verity vern vic vickie victor victoria vince viola violet
    virginia vishal wade wally walt warren wayne wendell wendi wendy wes will willie willow wolf woody wren zinnia
    """)

  /// They are months too.
  static let months = words("april august jan jun june may")

  /// They stand between the parts of a name, and are written small.
  static let particles = words(
    """
    al bin bint da dal das de del della den der di do dos du e el ibn la las le los ten ter van vom von y zu zum zur
    ‘t ’t
    """)

  /// They join the words of a sentence, and with a capital they can be the last part of a name: *Nguyen Van To*.
  static let alsoJoining = words(
    """
    an do ha he her in me my on so to you
    """)

  /// Somebody comes after them more often than something.
  static let beforePeople = words(
    """
    and between by for from of to with
    """)

  /// Somebody's name follows.
  static let titles = words(
    """
    dame dr frau herr madame miss mlle mme monsieur mr mrs ms mx prof professor señor señora signor signora sir
    """)

  /// Between two people.
  static let and = words("and et und y e")

  /// They follow somebody's name.
  static let suffixes = words(
    """
    ba bsc cbe cga cma cpa dds dmd dvm esq esquire ii iii iv jd jr kc llb llm ma mba mbe md mp msc obe phd qc rn sr
    """)

  /// After a comma they say something about somebody: *Miller, born 9 June 1994*.
  static let besidePeople = words(
    """
    aged born called deceased living of residing who
    """)

  /// Whoever is called one of these on a form is named right after it: *Tenant Miller*.
  static let roles = words(
    """
    agent applicant attention beneficiary borrower buyer child client contact customer debtor doctor driver employee father
    guarantor guardian landlord lawyer lender lessee lessor mother name occupant owner parent partner patient payee physician
    signed spouse student surname tenant trustee witness
    """)

  private static func words(_ list: String) -> Set<String> {
    Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
