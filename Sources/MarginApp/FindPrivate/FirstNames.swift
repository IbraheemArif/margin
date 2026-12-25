/// What people are called first, in many languages. It says that two words with capitals can be somebody, and it is only one
/// reason among others: whoever isn't in it is found by a title, a label or a greeting as well.
///
/// The list was written for this app from what is commonly known, and copied from nowhere. **No name that stands in one of
/// the papers in `Tests/Papers` may be added to it.** `PrivatePapersTests` measures on those how much is missed, and a list
/// that knows them would say that it is better than it is. `WordListsTests` looks after that.
///
/// They are in small letters and without accents. A star marks those that are words of a language as well, so that they say
/// less by themselves.
enum FirstNames {
  enum Kind {
    case name
    /// *Frank*, *Joy*, *Bill*
    case alsoWord
  }

  static func kind(_ small: String) -> Kind? {
    if let kind = all[small] { return kind }
    // The Mac brings a few hundred of its own.
    guard OldWords.names.entry(small) != .init() else { return nil }
    return OldWords.words.hasCommon(small) ? .alsoWord : .name
  }

  /// Of names as they are written on a page: *Anna-Lena* is one if *Anna* is.
  static func kind(of token: Token) -> Kind? {
    if let kind = kind(token.small) { return kind }
    guard let first = token.small.split(separator: "-").first, first.count < token.small.count, first.count > 1 else {
      return nil
    }
    return kind(String(first))
  }

  static let all: [String: Kind] = {
    var all: [String: Kind] = [:]
    for name in list.split(whereSeparator: \.isWhitespace) {
      if name.hasSuffix("*") { all[String(name.dropLast())] = .alsoWord } else { all[String(name)] = .name }
    }
    return all
  }()

  private static let list = [
    english, french, german, southern, eastern, turkishAndArabic, southAsian, eastAsian, african,
  ].joined(separator: " ")

  // English, for girls and boys
  private static let english =
    """
    aaron adam adele adrian adriana aimee alan* alana alastair albert alex alexander alexis alfie alfred alicia \
    alison* alistair allan* allen allison alyssa amanda amy* andrea andrew angela angus anita ann* anna* anne annette \
    annie anthony archer* archie ariel* arnold arthur ashley ashton aubrey audrey avery bailey* barbara barry* \
    beatrice belinda bella ben* benjamin* bernard bernice bert bertha beryl* beth* betty* beverley beverly bill* \
    billy* blair* blake* bob* bobby* bonnie brad* bradley brandon brenda brendan brett* brian bridget brooke bruce \
    bryan bryce bryn byron callum calvin cameron carl* carla carol* caroline* carolyn carrie carson casey cathy cecil \
    cecilia celia charlene charles charlie cheryl chloe chris christina christopher cindy claire clara clarence \
    clarissa clark* claude claudia clayton clifford clive* clyde colin* connie connor corey cory courtney craig curtis \
    cynthia dan* dana danielle danny darcy darren dave david dawn* dean* debbie deborah debra deirdre denis denise \
    dennis derek desmond diana diane dianne dominic don* donald donna* dora doreen doris dorothy doug douglas drew* \
    duncan dustin dylan eddie edgar edith edmund edward edwin eileen elaine* eli elias elijah elise eliza elizabeth \
    ellen ellie elliott elsa elspeth emerson emily emma* enid eric* erik erika* erin ernest ernie esther ethan eugene \
    eva evan evelyn evie felix fergus floyd frances francis frank* franklin* fred freda freddie frederick gabriel gail \
    gareth garry gary gavin gemma* gene* geoff geoffrey george gerald gerard gilbert* gina glen* glenda glenn gloria* \
    gordon graham* grant* greg gregory griffin* gus guy* gwen hailey hank* hannah harley harold harriet harris \
    harrison harry* harvey hayden hayley hazel* heather* hector* heidi helen helena henry* herbert herman hilary hilda \
    holly* howard hubert hugh humphrey hunter* ian irving isaac isabella ivan jack* jackie jackson jacob jade* jake* \
    jamal james jamie janet janice jared jasmine* jason jasper* jay* jeanette jeff* jeffrey jemima jenna* jennifer \
    jenny* jeremy jerome jerry* jesse jessica jill* jim jimmy* joan joanna joanne jocelyn jodie joe* joel joey* john \
    johnny jon jonah jonathan jordan* joseph josh* joshua joy* joyce judith judy julia julian juliana julie juliet june* \
    justin kai* karen karl kate kathleen kathryn kathy katie katrina kay* keith kelly* kelsey kelvin* ken* kendall \
    kendra kennedy kenneth kent* kerry* kevin kieran kimberly kirk* kirsten kirsty kit* kristen kristin kristina kurt \
    kyle* kylie lana lance* lara larry* laura* lauren laurence lawrence leah lena leo leon leonard leslie lester levi \
    lewis* liam lila linda lindsay lisa liz lois lola lorraine lottie louis louise lucas lucy* luke* luther lynda \
    lyndon lynette lynn mabel maddison madison maggie malachi malcolm mandy marc* marcia margot marian marilyn marion \
    marlene marsha marshall martha martin* martina marvin mary* mason* matilda matt* matthew maurice max maxwell* \
    maya* megan melanie melinda melissa melvin mia michael michelle mike* miles* miranda miriam mitchell molly* monica \
    morgan* morris* moses muriel myrtle* nadine nancy* naomi natalie natasha nathan neal* neil nelson* niall nicholas \
    nick* nicola nicole nigel nina noel* norman* oliver oscar oswald owen pam* pamela paul paula peggy* peter* petra \
    phil philip phillip quentin quincy quinn rachel ralph* randall randy* raphael raquel ray* raymond rebecca reece \
    rena renee rex* rhonda richard rick* ricky riley* rita* robert roberta robin* robyn rod* rodney* roger* roland ron \
    ronald ronan ronnie rory* rosa rosalie rosie ross* roxanne rudolph rufus* rupert russell ryan sabrina sally* sam* \
    sammy* samuel sandra sandy* sara sarah saul scott sean seth* seymour shane shannon sharon shaun shawn sheila \
    shelley sherman shirley sidney silas silvia simon sophie stacey stacy stanley stephanie stephen steve steven* \
    stewart stuart susan suzanne tabitha tammy* tanya tara* tasha taylor ted* teresa terry* tessa theo thomas tim \
    timothy* todd tommy* toni tony* tracey tracy trent tricia trina tristan troy* tyler valerie vanessa vera* vernon \
    vic vicky victor* vince vincent* wade* walter* wanda warren* wayne wendy whitney willa willard william winston \
    wyatt yasmin yolanda yvonne zach zack zelda zoe
    """

  // French
  private static let french =
    """
    adrien agnes alain alexandre alexia* amelie anatole andre angelique* anouk antoine armand arnaud astrid aude \
    auguste aurelie aurore* axel benoit berthe bertrand blaise boris bruno carine carole cecile celeste* celine \
    chantal christiane christophe claudine clement* clementine corinne* cyril damien davy* didier dominique dorothee \
    edouard elodie eloise emile emilie enzo estelle eugenie evelyne fabienne fanny florent* france* francine frederic \
    gabrielle gael gaetan gaspard gaston georges germain gilles ginette gisele gustave henri henriette herve honore \
    isabelle jacques jeanne joachim joelle josiane jules julien juliette justine karine laetitia laurent laurie lea* \
    leopold lise lucien ludivine ludovic manon marceau marcel* margaux marine* marius martine mathias mathieu mathilde \
    mathis matthieu maud* michel micheline monique nathalie nicolas noe olivier pascal pascale patrice* philippe \
    pierre rachid raoul remi renaud rene romain roxane sabine* sandrine serge* simone solange stephane* sylvain sylvie \
    thierry valentin virginie vivienne yann yannick yves
    """

  // German, Dutch and the north
  private static let german =
    """
    adalbert adolf adriaan albrecht alois alva anders andreas anja anke anneli annika anton arjan arne arno arvid \
    august* bart bastian benedikt bernd bernhard bettina bianca birger birgitta bjarne bjorn bodo bram brigitta \
    carsten cees christel clemens coen corinna cornelius dag* dagmar daniela detlev dieter* dirk* dorothea edda eero \
    egon einar elke elsbeth elvira emil emilia engelbert erich erkki ernst erwin evert* ewald fabian femke floris \
    folkert franz frederik* frida frieda friedhelm fritz* gabriele geert georg gerd gerhard gerrit gisela goran* \
    greger gregor gudrun gunnar gunter* gunther gustaf gustav hanna* hanne hannes hans* harald harm* hedda heike heiko \
    heiner heinrich heinz helga helmut hendrik henning heribert hermann holger horst* ilona inge ingegerd ingvar \
    isolde ivar jakob jana janina janneke jens johan johann johanna johannes* jonas josef jost juha julius jurgen \
    kalle karel karin karlheinz kaspar kasper katrin kees klaas klara klaus koen konrad konstantin* kristian lars \
    laszlo leander leif leonhard lina* linnea linus lisbeth liv lothar lotte ludvig ludwig luisa lukas maarten \
    magdalena magnus maja manfred manuela margareta margret marieke marit marita markus mathilda matthias matti* mette \
    mikael mikko mirjam moritz nadja natascha niclas niels nikolai nikolaus noor norbert olaf ole olof oskar pal* \
    paulina peder pekka per* pia* piet* ragnar rainer* ralf regina reiner reinhard rolf ronny roos rosemarie rudi \
    rudolf ruud sanne sigrid sigurd silke siri sonja soren stefan stefanie steffi stein* sten* stijn susanna susanne \
    sven sverre tanja tarja tarjei theodor thijs thorsten timo tone* torsten trond ulrich uwe valentina vidar viktor \
    viktoria vilhelm waldemar walther werner wessel wilhelm willem wim* wolf* wolfram*
    """

  // Spanish, Portuguese and Italian
  private static let southern =
    """
    abel adela adolfo adriano afonso agustin alberto alcides aldo alejandro alfonso* alfredo alida almeida alonso \
    altair alvaro amalia ambra amedeo angelina annalisa antonio araceli arianna armando arnaldo arturo battista belen \
    benito beppe bernardo bettino caetano camila camilo carlo carlos carlota carmela celso cesar cinzia claudio clelia \
    clemente cristina daniele danilo dario davide debora demetrio dino dirceu domingo donato duarte eduarda eduardo \
    elena eleonora eliana elio elisa emanuele emiliano emilio enrica enrique ernesto esteban estrella ettore eugenio \
    eusebio evandro ezequiel fabio fabiola fabrizio fatima federica federico felipe fernanda fernando fidel flavia \
    flavio fulvia fulvio gaia gerardo giacomo gianluca gianna gianni gil gilberto gilda gino giordano giorgia giorgio \
    giovanna giovanni giuditta giulia giuliano giulio giuseppe gonzalo graciela grazia guido guillermo gustavo hilario \
    horacio ignacio ignazio ippolito ismael ivo jacobo jacopo jaime jandira javier jimena joao joaquin jorge josefina \
    juan juana julieta julio* larissa lautaro leone leonel lia lidia lino* livia lorena lorenza lorenzo loretta luca \
    luciana luciano lucio ludovico luigi luis mafalda manfredi manolo manuel mara marcela marcello* marcelo marco* \
    marcos mariana mariano marilena mario marisa massimo matheus matias maura mauricio maximo michele miguel milagros \
    milena mirko moreno nadir* nazario neusa nieves nino nuria octavio ornella ottavio pablo* palmira paola paolo* \
    pascual* pasquale patricio paulo pedro* piero pietro rafael rafaela ramiro ramon raul reinaldo renato renzo \
    ricardo roberto rocio rodrigo rogelio roman* romano romina ronaldo rosalba rosanna rosario* roxana ruben sandro \
    serena sergio silvana silvano silvio sofia stefano susana tarcisio teodoro thiago tomas tosca umberto valdemar \
    valeria valter vicente vincenzo virgilio vito vitor viviana wagner wilson ximena
    """

  // The east of Europe
  private static let eastern =
    """
    agnieszka albin aleksander aleksandr aleksandra aleksei alena alexandros alina alla anca andreea andrei andrej \
    andrzej aneta angelika antoni antonin apostolos artem asen aspasia attila beata* bela* christos corina cyprian \
    daria dariusz darko denys dimitar dimitri dimitrios dmitri dominik dragan dumitru ekaterina evangelia ferenc \
    florin* gabor georgi grigori gyula henryk ignacy igor ilias ilie ilya imre inna ioannis ion* irina ivanka janos \
    janusz jaroslav jelena jerzy jiri jozef kamila karol karolina katerina kazimierz klaudia konstantinos kostas \
    krzysztof kyriakos lajos larisa lech* leonid liviu lucian lyudmila maciej magda marcin marek marko mihai mihail \
    mikhail milan milos mircea miroslav nadezhda natalya nikita nikola nikolay nikos octavian oleg pavel petar petr \
    petro radek radu romana sandor sasha* sergei slobodan socrates sorin stanislav stanislaw svetlana tadeusz taras \
    tatiana tatyana tomislav vaclav vadim vanya violetta vitaly vlad vladimir vladislav volodymyr witold wojciech yana \
    yannis yaroslav yelena yevgeny yulia yuri zoltan zoran
    """

  // Turkish, Arabic, Persian and Hebrew
  private static let turkishAndArabic =
    """
    abbas* abdel abdullah abu* adnan afshin aharon ahlam ahmad ahmed ahmet aisha ali alper amal amani* amina amir* \
    amira amit ammar amos anas anwar arash arif arman asher ashkan asim asma assia avi aviv avraham aya ayala azar \
    aziz bahar* baruch batya bayan bilal can* ceren chaim chana cyrus* dariush dina dogan driss ebrahim ehsan ehud \
    emir* ender* erdal erdogan eyal ezra fahad faisal farah fares farid farida farouk fatiha* gershon gideon habib \
    hadas hadi haider hakim* hamed hamid hamza* hana hasan* hassan hicham hilal hisham houshang husain hussain hussein \
    ibrahim ido ilyas imran irfan ismail itamar jahangir jalil jamil javad kamal kamran kemal khadija khaled khalid \
    khalil ladan lama* layla madiha mahdi mahmoud mahmud majid malek malik* mandana maryam mehmet meir metin mitra* \
    mohamad mohamed mohammad mohammed mohsen moshe mourad muhammad muhammed munir murat musa mustafa nabila nader \
    najwa narges nasreen nasrin nasser nebahat nima noam nour oguz okay* omer* orhan osama othman payam rachida rafiq \
    rahim raja* rana* reza rina rotem saad sabah sabri saeed salem salih salim salma* samar sami sana sanaa selim \
    sevil sevim shahram shira shmuel sibel simin sina* sinan sivan soraya sukru suleiman suleyman sultan* suzan tahir \
    tal* talal tamar taner tarek tarik tariq uri usama usman walid yaakov yasin yasir yosef youssef yunus yusuf yuval \
    zahra zaid zainab
    """

  // South Asia
  private static let southAsian =
    """
    abhijit abhinav aditi akash akshay amita amitabh amrita* anil* anindya anjali anjana ankur anuj arjun* ashok \
    ashwin ashwini asif atul avinash ayesha ayush balaji bharat bharati chandra deepa deepak devi* dhruv dilip dinesh \
    divya durga farhan ganesh gautam gita hari hema* indira indra iqbal ishaan ishita jayant jitendra kabir kamala* \
    karan kartik kiran kumar madhav manoj mayank mayur meena mukund naina naveen neha nisha nitin prakash pranav \
    prasad pratik radha raghav raghu rahul raj* rajeev rajendra rajesh rajiv rakesh raman ramesh ranjit rashmi ravi \
    rehana sadaf sahil sakshi samina sanjay sanjeev shahid shankar shashi shazia shilpa shreya shyam simran sohail \
    sourav sridhar srikanth srinivas sudhir sunil sushma swati tanvi umesh varsha* vidya* vikas vikram vinay vinod \
    vishal vivek yash zakir
    """

  // China, Korea, Japan and Vietnam, as they are written in our letters
  private static let eastAsian =
    """
    aiko aki akiko akira asuka ayaka azusa chang* chao* chau chen cheng* chi* chien* chika chiyo chun* dai daichi \
    daisuke dao* dat diem* dinh dong* duc fang* feng fumiko gang* gen* gia goro hai hanako hang hao* haruki hau* \
    hideki hideo hikaru hinata hiromi hiroshi hiroto hiroyuki hitomi hitoshi hoai hong* hongwei huy hyun ichiro izumi \
    jia jian jing* jun kaede kana* kang* kaori kaoru kazuhiro kazuki kazuo kei keiko keisuke kenta khoa khoi kiyoshi \
    koji kota lam* lei* lien* lili lin* long* lulu* mai maki* mami mamoru mana* masashi meng* mika miki min* ming* \
    minh minho nam* nana* nanami naoto ning noboru peng phuong ping* qing rie* risa saki* sakura sang* satoshi seiji \
    shan* shen shinji shinya shiro son* song* sota susumu tai* taichi taiga* takao takayuki takeo takeshi takumi \
    takuya tam* tan* tao* tatsuya tetsuo thai thuy tian tien* tin* ting* tri* tuan* viet wei wen* xiang xiao xin yan* \
    yang* yasuo yen* yin* yoichi yoko yong yoshi yoshiko yuan* yuichi yuki yukio yumi yun zedong zheng zhi
    """

  // Africa and the Pacific
  private static let african =
    """
    abeba abena abiola ade* akosua ama* amadou* aminata ayanda ayo binta buhle chioma desta dikembe efua eshe esi \
    fanta fatou femi genet* girma gugu* haile hamisi hemi imani issa jabari juma karim kehinde kiri* kojo kwame kwasi \
    kwesi mamadou mandla mariama mele* mere* moana moussa nandi* neema neo* palesa rangi rawiri rudo sade* salif sekou \
    selam solomon* tama tamika tane* thabo tobi wangari zanele zola
    """
}
