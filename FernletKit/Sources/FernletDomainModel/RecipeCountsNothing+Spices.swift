// RecipeCountsNothing+Spices.swift
// FernletDomainModel
//
// The spices, herbs, blends and flavourings that count nothing in a recipe (the owner's Spice picks, approved 2026-12-03):
// USDA has no row of them and a recipe uses a spoon. Exact words only, unlike the first two lists' blends: an ending
// ("powder", "seasoning") is never added. How much of one counts nothing is `RecipeCountsNothing.Amount`'s. Left out: matcha,
// xanthan gum and vanilla bean, which the first two lists weigh as foods.
//
// FROZEN ENGLISH AND SPANISH MATCHING INPUTS, folded and in the singular, never shown: `RecipeSpiceListTests` pins them.

import Foundation

public nonisolated extension RecipeCountsNothing {
    /// Paprika, chiles and peppers (owner-approved 2026-12-03).
    private static let peppersCountingNothing = """
        grain of paradise, melegueta pepper, alligator pepper, grains of selim, uda seed, uziza seed, ehuru, calabash nutmeg
        indian long pepper, cubeb, kabab chini, timut pepper, ground grain of paradise, grain of selim, uda pod, hwentia
        ehuru seed, ground ehuru, african nutmeg, uziza pepper, ground uziza seed, ashanti pepper
        gochugaru, gochugaru flake, gochugaru powder, gochujaru, gochukaru, gochugaru chili flake, korean chili flake
        korean chilli flake, korean red chili flake, korean red pepper flake, korean pepper flake, korean hot pepper flake
        korean red pepper powder, korean chili powder, korean chilli powder, korean red chili powder, piri piri flake
        peri peri flake, piri piri chilli flake, peri peri chilli flake
        chili thread, chilli thread, red chili thread, red chilli thread, korean chili thread, red pepper thread, silgochu
        """

    /// Indian and South Asian (owner-approved 2026-12-03).
    private static let southAsianCountingNothing = """
        kasuri methi, kasoori methi, kasturi methi, kasuri methi leaf, kasuri methi powder, crushed kasuri methi
        dried fenugreek leaf, dry fenugreek leaf, fenugreek leaf, dried methi, dried methi leaf, kasuri
        ajwain, ajwain seed, ajowan, ajowan seed, ajwan, ajwain powder, carom seed, carom, bishop's weed
        kalonji, kalonji seed, kalongi, nigella seed, nigella, nigella sativa, black onion seed, onion seed
        black cumin seed, black cumin, charnushka
        shahi jeera, shah jeera, shahi zeera, shahjeera, kala jeera, black jeera
        dhana jeera powder, dhana jiru, dhania jeera powder, coriander cumin powder, cumin coriander powder
        turmeric root, fresh turmeric, fresh turmeric root, raw turmeric, kachi haldi, turmeric leaf
        amchur, amchoor, aamchur, amchur powder, amchoor powder, dry mango powder, dried mango powder, green mango powder
        raw mango powder
        anardana, anardana powder, anardana seed, ground anardana
        kokum, dried kokum, kokum petal, kodampuli, kudampuli, malabar tamarind, goraka
        kadi patta, kadhi patta, kari patta, curry patta, curry leave, curry leaf sprig, sprig of curry leaf, sprig curry leaf
        hing, hing powder, heeng, asafetida, asafetida powder, asafoedita
        panch phoron, panch phoran, panch phoren, panch puran, bengali five spice, indian five spice
        garam masala spice, garam masala spice mix, garam massala, garam marsala, gram masala, homemade garam masala
        punjabi garam masala, kashmiri garam masala, garam masla, garam masalla, tandoori masla
        whole garam masala, khada masala, khada garam masala, whole spice, mixed whole spice, biryani whole spice
        kitchen king masala, kitchen king, sabzi masala, sabji masala, mixed masala, masala powder, masala spice
        masala spice mix
        chat masala, chaat masla, chat masala powder, fruit chaat masala, pizza masala, pasta masala, magic masala
        tastemaker, indian spice, indian spice mix, indian spice blend, indian seasoning
        tandoori spice, tandoori seasoning, tandoori powder, tandoori spice mix, tandoori spice blend, tandoori masala mix
        tikka masala powder, tikka masala spice, tikka masala spice mix, tikka masala spice blend, tikka masala seasoning
        tikka spice, tikka spice mix, tikka seasoning, chicken tikka seasoning
        biryani masala, biriyani masala, biryani spice, biryani spice mix, biryani seasoning, pulao masala, pilau masala
        pilau spice, pilau rice spice, xawaash, tea masala
        chole masala powder, chana masala powder, channa masala powder, chana masala spice, chana masala spice mix
        chana masala seasoning
        pav bhaji masala, pav bhaji masala powder, pav bhaji spice
        meat masala, meat masala powder, chicken masala powder, mutton masala powder, kadai masala powder, karahi spice mix
        chicken spice mix
        rogan josh masala, rogan josh spice, rogan josh spice mix, vindaloo masala, vindaloo spice, vindaloo spice mix
        balti masala, balti spice mix, madras spice mix
        rasam powder, rasam podi
        goda masala, kala masala, malvani masala, kolhapuri masala
        chettinad masala, chettinad masala powder, kerala meat masala
        bassar mix, basaar mix, basaar masala, bottle masala, east indian bottle masala
        achari masala, achar masala, achaar masala, pickle masala
        jaljeera, jaljeera powder, jal jeera, pani puri masala
        chaas masala, buttermilk masala, raita masala
        chai masala, chai masala powder, chai spice, chai spice mix, chai spice blend, ground chai spice, masala chai spice
        tea masala powder, quatre epices, especias chai
        sandwich masala, bombay sandwich masala, frankie masala
        masala ae magic, maggi masala ae magic, maggi magic masala, maggi tastemaker
        bhaja masala, bhaja moshla
        dagad phool, kalpasi, stone flower, black stone flower, marathi moggu, nagkesar
        ratan jot, alkanet root
        timur, timur pepper, timmur, triphal, tirphal, jimbu, andaliman
        radhuni, wild celery seed
        kachri powder
        kewra water, kewra, kewra essence, kewda water, keora water, meetha attar
        """

    /// Middle Eastern and African (owner-approved 2026-12-03).
    private static let middleEasternAndAfricanCountingNothing = """
        ground sumac, sumac spice, sumak, sumach
        zatar, za'atar spice, zaatar spice, zatar spice, za'atar spice mix, zaatar mix
        baharat spice, baharat spice mix
        seven spice, 7 spice, lebanese seven spice, lebanese 7 spice, arabic 7 spice, middle eastern 7 spice, shichimi
        nanami togarashi, togorashi, togarashi spice, japanese seven spice, japanese 7 spice
        middle eastern spice, middle eastern spice mix, middle eastern seasoning, arabic spice, lebanese spice mix
        turkish seasoning, mediterranean spice mix
        kabsa spice, kabsa spice mix, kabsa masala, mandi spice, mandi masala, machboos spice, bezar
        hawaij, hawaij spice, hawaij spice mix
        shawarma spice mix, shawarma powder, shawarma masala, shawarma rub, chicken shawarma seasoning
        chicken shawarma spice, shwarma seasoning, shwarma spice
        falafel spice, falafel seasoning, shakshuka spice, shakshuka seasoning, shish tawook seasoning, kibbeh spice
        ras al hanout, ras el hanut, ras el hanout spice, ras el hanout spice mix
        moroccan spice, moroccan spice mix, moroccan seasoning, tagine spice, tagine spice mix, merguez seasoning
        chermoula spice
        tabil, tabil spice
        advieh, advieh spice, persian spice mix
        dried lime, black lime, dried black lime, omani lime, limoo amani, limu omani, loomi, ground dried lime
        golpar, ground golpar
        saffron water, bloomed saffron, brewed saffron, steeped saffron
        mahlab, mahleb, mahlep, mahlepi, ground mahlab, ground mahleb
        mastic tear, mastic resin, ground mastic, mastiha tear, mastiha powder
        uziza leaf, utazi
        aidan fruit, prekese, uyayak
        pepper soup spice, pepper soup spice mix, pepper soup seasoning, ground pepper soup spice
        banga spice, banga soup spice, oburunbebe stick, mbongo spice
        waakye leaf, sorghum leaf, dried sorghum leaf, millet leaf, kunafa color, kunafa food coloring
        lahmacun spice, adana spice, adana kebab spice, adana kebab seasoning, seekh kebab spice, seekh kebab seasoning
        bukhari spice
        """

    /// East and Southeast Asian (owner-approved 2026-12-03).
    private static let eastAsianCountingNothing = """
        star anise pod, whole star anise, ground star anise, star aniseed, star anis, star annise, anise star, chakra phool
        chakri phool, anis estrella, anis estrellado, estrella de anis
        pandan leaf, pandan, dried pandan leaf, screwpine leaf, rampe, rampe leaf
        sichuan peppercorn, szechuan peppercorn, szechwan peppercorn, sichuan pepper, szechuan pepper, ground sichuan pepper
        ground sichuan peppercorn, ground szechuan peppercorn, sichuan peppercorn powder, green sichuan peppercorn, huajiao
        hua jiao, sansho, sansho pepper, sansho powder, pimienta de sichuan
        sansho peppercorn, kinome
        fresh green peppercorn, young green peppercorn, thai green peppercorn, green peppercorn in brine
        brined green peppercorn, pickled green peppercorn
        five spice mix, chinese five spice mix, 5 spice mix, chinese 5 spice mix
        thirteen spice, 13 spice, chinese thirteen spice, chinese 13 spice
        mala seasoning, mala powder, mala spice, mala spice mix
        xinjiang spice, xinjiang seasoning, chinese bbq spice, chinese bbq seasoning, shaokao seasoning, chinese spice mix
        chinese spice blend
        pho spice, pho spice packet, pho spice mix, pho spice bag, bak kut teh spice, bak kut teh spice packet
        samgyetang herb
        galangal, galangal root, galanga, ground galangal, dried galangal, galangal powder, thai ginger, lengkuas
        sand ginger, kencur, fingerroot, krachai, ground sand ginger, dried sand ginger, aromatic ginger, grachai
        torch ginger, torch ginger flower, torch ginger bud, ginger flower, bunga kantan
        myoga, myoga ginger
        dried lemongrass, lemongrass powder, ground lemongrass
        makrut lime leaf, kaffir lime leaf, kafir lime leaf, kefir lime leaf, thai lime leaf, lime leaf, kaffir lime, makrut
        hoja santa, avocado leaf, banana leaf, lotus leaf, corn husk, hoja de lima, hoja de limon, hoja de aguacate
        hoja de platano, hoja de maiz
        vietnamese cilantro, hot mint
        rau om
        la lot, la lot leaf, lolot leaf, cha plu
        vietnamese herb, thai herb, asian herb, mixed asian herb
        green shiso leaf, red shiso leaf, purple shiso, purple shiso leaf, oba leaf, dried shiso, japanese basil
        korean perilla leaf, kkaenip, kkaetnip, korean sesame leaf, wild sesame leaf, vietnamese perilla, purple perilla
        mitsuba leaf, japanese parsley
        coriander root, cilantro root, coriander root and stem
        salam leaf, daun salam, indonesian bay leaf
        kombu, konbu, dried kombu, kombu seaweed, kombu piece, kombu strip, kombu sheet, dashi kombu, dashima, dried kelp
        dashi packet, dashi pack, dashi sachet
        kombu powder, kelp powder, kelp granule, kelp flake, seaweed powder
        aonori, ao nori, aonori flake, nori flake, nori powder, seaweed flake, kizami nori
        magic sarap, maggi magic sarap, ginisa mix, all in one seasoning
        asam keping, asam gelugur, tamarind slice, dried tamarind slice
        wasabi powder, powdered wasabi, wasabi en polvo
        yuzu kosho, yuzukosho, yuzu kosho paste
        dried osmanthus, dried chrysanthemum, dried chrysanthemum flower, butterfly pea, sakura blossom
        """

    /// Mexican, Latin and Caribbean (owner-approved 2026-12-03).
    private static let latinCountingNothing = """
        culantro, culantro leaf, sawtooth coriander, sawtooth herb, recao, ngo gai, shado beni, shadow beni, chadon beni
        chandon beni, bandhania, hoja de culantro, hoja de recao, shadow benny
        annatto, annatto seed, annatto powder, ground annatto, anatto, atsuete, achuete, achiote powder, ground achiote
        achiote seed, achiote molido, achiote en polvo, semilla de achiote, onoto
        frozen banana leaf, plantain leaf, bamboo leaf, dried bamboo leaf, dried lotus leaf, dried corn husk, hoja de elote
        hoja de tamal, totomoxtle
        cuban oregano, oregano brujo, broadleaf thyme, broad leaf thyme, spanish thyme
        hoja santa leaf, dried hoja santa, mexican pepper leaf, mexican pepperleaf, root beer leaf, yerba santa, hoja de acuyo
        dried avocado leaf, ground avocado leaf, avocado leaf powder, hoja de aguacate seca
        huacatay paste, pasta de huacatay, huacatay leaf, black mint paste, peruvian black mint
        west indian bay leaf, bay rum leaf
        amchar masala, duck and goat seasoning, duck and goat masala
        sazonador, sazonador total, sazonador completo, complete seasoning, badia complete, badia complete seasoning
        goya adobo, adobo goya, adobo en polvo, adobo seco, adobo con pimienta, adobo spice, adobo all purpose seasoning
        sazon with culantro and achiote, sazon culantro y achiote
        tajin clasico, tajin clasico seasoning, tajin chili lime seasoning, chili lime seasoning, chile lime seasoning
        chilli lime seasoning, chile limon en polvo, cilantro lime seasoning, chipotle lime seasoning
        jamaican jerk seasoning, caribbean jerk seasoning, dry jerk seasoning, jerk rub, jerk dry rub, dry jerk rub
        jerk spice rub, jerk spice mix, jerk powder, jamaican jerk spice
        caribbean seasoning, caribbean spice, jamaican seasoning
        mexican seasoning, mexican spice, mexican spice mix, mexican spice blend, tex mex seasoning, tex-mex seasoning
        tex mex spice, southwest seasoning, southwestern seasoning, chipotle seasoning, carne asada seasoning
        carne asada rub, pollo asado seasoning, birria seasoning, pozole seasoning, menudo seasoning, menudo spice mix
        chimichurri seasoning, chimichurri spice, chimichurri rub, dried chimichurri, dry chimichurri, chimichurri seco
        cuban seasoning, cuban rub, mojo seasoning, churrasco seasoning, picanha seasoning
        """

    /// European and American herbs (owner-approved 2026-12-03).
    private static let herbsCountingNothing = """
        licorice root, liquorice root, licorice powder, liquorice powder, mulethi, file powder, gumbo file, hibiscus
        dried hibiscus, hibiscus flower, dried hibiscus flower, hibiscus petal, hibiscus powder, flor de jamaica
        dried sorrel, sorrel flower, zobo leaf, mauby bark
        lemon verbena, lemon balm, fennel frond, fennel pollen, lovage, hierba luisa, shiso, shiso leaf, perilla leaf
        vietnamese coriander, vietnamese mint, rau ram, huacatay, papalo, guascas, mastic, mastic gum
        ground blue fenugreek, utsko suneli
        imeretian saffron, dried marigold petal, ground marigold, calendula flower
        safflower thread, safflower flower, turkish saffron, mexican saffron, azafran de bolita, azafrancillo
        colorante para paella, colorante de paella, paellero, paella seasoning, paella spice, sazonador de paella, bijol
        juniper berry, juniper, dried juniper berry, crushed juniper berry
        fresh lovage, dried lovage
        fresh tarragon, fresh tarragon leaf, tarragon sprig, fresh chervil, fresh marjoram, fresh oregano
        fresh oregano leaf, oregano sprig, fresh sage, fresh sage leaf, sage leaf, sage sprig, oregano fresco
        hoja de salvia, ramita de perifollo
        bouquet garni, herb bundle, herb bouquet, fines herbes, herb, fresh herb, dried herb, mixed fresh herb, herb blend
        tuscan seasoning, hierba fresca, hierba aromatica, sazonador italiano, fines herbs, fine herbes, herbs of provence
        provence herb, herbes de province, herb de province, fresh chopped herb, dried herb mix, freeze dried basil
        freeze dried oregano, freeze dried thyme, freeze dried herb
        horseradish powder, dried horseradish
        wattleseed, wattle seed, saltbush, aniseed myrtle, strawberry gum, ground wattleseed
        cherry leaf, currant leaf, blackcurrant leaf, horseradish leaf
        """

    /// Blends and rubs (owner-approved 2026-12-03).
    private static let blendsAndRubsCountingNothing = """
        kebab spice, kebab seasoning, kabob seasoning, kofta spice, kofta seasoning, kofte spice, gyro seasoning
        greek spice mix, greek spice blend, souvlaki seasoning, mediterranean seasoning, mediterranean spice, lamb seasoning
        lamb rub
        peri peri spice, piri piri spice, peri peri powder, piri piri powder, peri peri rub, piri piri rub, peri peri masala
        peri peri spice mix
        jollof spice, jollof spice mix, jollof seasoning, jollof rice seasoning, kelewele spice
        braai spice, biltong spice, chicken spice, bbq spice, bbq dry rub, barbecue seasoning, barbecue rub, steak rub
        steakhouse seasoning, brisket rub, beef seasoning, meat seasoning, chicken seasoning, chicken rub
        rotisserie chicken seasoning, seafood seasoning, fish seasoning
        khmeli suneli, hmeli suneli, khmeli suneli spice mix, utskho suneli, georgian spice mix
        plov spice, plov seasoning, shashlik seasoning, char masala, chaar masala, afghan spice mix
        salt and pepper seasoning, salt and chilli seasoning, salt and chili seasoning, chinese salt and pepper seasoning
        chinese salt and chilli seasoning, salt and pepper spice mix, spice bag seasoning, spice bag spice mix
        umami mushroom seasoning
        sazon goya, goya sazon, sazon con achiote, sazon with achiote, sazon con culantro y achiote, sazon con azafran
        sazon tropical, sazon completa
        especias, mezcla de especias, especias italianas, condimento italiano, hierbas italianas, finas hierbas
        hierbas finas, hierbas de olor, hierbas provenzales, hierbas de provenza, cinco especias, polvo de cinco especias
        cinco especias chinas
        spice, seasoning, spice mix, spice blend, spice mixture, spice rub, rub, herb and spice, seasoning of choice
        spice of choice
        lemon pepper rub, lemon pepper dry rub, lemon pepper spice, lemon pepper salt, salt free lemon pepper
        meat tenderizer, meat tenderiser, unseasoned meat tenderizer, seasoned meat tenderizer
        cajun spice mix, cajun seasoning mix, cajun rub, cajun dry rub, cajun blackening seasoning, louisiana seasoning
        homemade cajun seasoning, low sodium cajun seasoning, salt free cajun seasoning, cajan seasoning, cajin seasoning
        blackened seasoning, blackened spice, blackened rub, blackened spice mix, blackening spice, blackening rub
        homemade blackened seasoning
        creole spice, creole seasoning mix, creole rub, tony chachere's creole seasoning
        tony chachere's original creole seasoning, tony's seasoning, tony's creole seasoning, tony cachere, tony chacherie
        slap ya mama, slap ya mama seasoning, slap ya mama cajun seasoning, slap yo mama, slap your mama, slap ya momma
        crab boil seasoning, zatarain's crab boil, liquid crab boil, seafood boil seasoning, shrimp boil seasoning
        crawfish boil seasoning, shrimp and crab boil seasoning, boil seasoning
        emeril's essence, emeril's original essence, emeril's creole seasoning, bayou blast
        poultry magic, meat magic, seafood magic, blackened redfish magic
        gumbo file powder
        bay seasoning, chesapeake bay seasoning, chesapeake seasoning, crab seasoning
        kinder's seasoning, kinder's the blend, kinder's the blend seasoning, kinder's rub
        dan-o's seasoning, dan o's seasoning, dano's seasoning, dan-o's original seasoning, dan-o's spicy seasoning
        flavor god, flavor god seasoning, flavour god seasoning
        weber seasoning, weber steak seasoning, weber kick'n chicken, weber kickin chicken, weber kick'n chicken seasoning
        weber kickin chicken seasoning, kick'n chicken seasoning, kickin chicken seasoning
        grill mates seasoning, mccormick italian seasoning, mccormick steak seasoning, mccormick montreal steak seasoning
        mccormick all purpose seasoning
        montreal seasoning, montreal spice, montreal steak spice, montreal steak rub, montreal chicken seasoning
        montreal chicken spice, chicago steak seasoning
        spg, spg seasoning, spg rub, spg blend, spog, spog seasoning, salt pepper garlic seasoning
        turkey rub, turkey dry rub, turkey seasoning, poultry rub
        pork rub, pork dry rub, pork seasoning, rib rub, rib dry rub, rib seasoning, butt rub
        mesquite seasoning, hickory seasoning, applewood seasoning, smokehouse seasoning, coffee rub, espresso rub
        meat church seasoning, meat church holy cow, meat church holy gospel, meat church holy voodoo, traeger rub
        traeger seasoning
        everglades seasoning, cavender's, cavender's seasoning, cavender's greek seasoning
        dry italian seasoning, homemade italian seasoning, italian seasoning mix, italian spice, italian spice mix
        itallian seasoning, tuscan herb seasoning, pizza seasoning, pizza herb, pasta seasoning, bread dipping seasoning
        aglio olio seasoning
        garlic herb seasoning, garlic & herb seasoning, garlic herb blend, garlic and herb blend
        roasted garlic and herb seasoning, savory herb seasoning, lemon herb seasoning, lemon and herb seasoning
        lemon garlic seasoning, garlic rosemary seasoning, garlic seasoning, green goddess seasoning
        garlic pepper, garlic pepper seasoning, garlic & pepper seasoning, garlic and pepper seasoning, garlic parsley salt
        garlic and parsley salt, garlic parsley seasoning, sazonador de ajo
        no salt seasoning, salt free seasoning, salt free seasoning blend, no salt added seasoning
        organic no salt seasoning, kirkland no salt seasoning, dash seasoning, mrs dash garlic and herb, mrs dash original
        mrs dash table blend, spike seasoning, 21 seasoning salute
        all seasoning, all purpose rub, all purpose spice, all purpose seasoning mix, multi purpose seasoning
        everyday seasoning, house seasoning, ap seasoning, ap rub
        trader joe's umami seasoning, trader joe's chile lime seasoning, trader joe's green goddess seasoning
        south african smoke seasoning
        buffalo seasoning, buffalo rub, buffalo dry rub, frank's red hot seasoning, frank's redhot seasoning
        french fry seasoning, fry seasoning, chip spice, potato seasoning, vegetable seasoning, veggie seasoning
        avocado seasoning, sandwich seasoning, hoagie seasoning
        popcorn seasoning
        burger rub, hamburger seasoning, smash burger seasoning, sausage seasoning, breakfast sausage seasoning
        italian sausage seasoning, bratwurst seasoning
        pickling spice, mixed pickling spice, pickling spice mix, corned beef spice, corned beef seasoning
        corned beef spice packet, corned beef seasoning packet, pastrami rub, pastrami spice, pastrami seasoning
        black truffle seasoning, sabatino truffle zest
        nashville hot seasoning, nashville hot spice, nashville chicken seasoning, hot chicken seasoning
        italian seasoning blend, creole seasoning blend, all purpose seasoning blend, greek seasoning blend
        steak seasoning blend, montreal steak seasoning blend
        dill pickle seasoning, pickle seasoning, salt and vinegar seasoning
        condimento para carne, condimento para pollo, condimento para arroz, condimento para pizza, sazonador para carne
        sazonador para pollo, sazonador cajun, especias mixtas, especias morunas, especias para pinchos, especias al gusto
        provenzal
        savory seasoning, spicy seasoning, onion and herb seasoning, jalapeno seasoning, habanero seasoning
        hatch chile seasoning, green chile seasoning, tzatziki seasoning, chili rub, chili lime rub, ancho rub
        nashville seasoning, chorizo seasoning, peruvian seasoning, korean seasoning, marinara seasoning
        oil dipping seasoning, pork chop seasoning, garlic rub, smoky seasoning, ham seasoning, wild game seasoning
        grill seasoning, grilling seasoning, grill rub, ground beef seasoning, chorizo spice, bean seasoning
        air fryer seasoning, tofu seasoning, szechuan seasoning, sichuan seasoning, sichuan spice mix, thai seasoning
        thai spice mix, thai 7 spice, asian seasoning, asian spice mix, asian spice blend
        """

    /// Dried onion, garlic, vegetables (owner-approved 2026-12-03).
    private static let driedVegetablesCountingNothing = """
        porcini mushroom powder, dried porcini powder
        celery powder, celery flake, dried celery flake, dried celery, dried celery leaf, apio en polvo
        leek powder, chive powder, scallion powder, green onion powder, spring onion powder, dried scallion
        dried green onion, dried spring onion
        """

    /// Salts (owner-approved 2026-12-03).
    private static let saltsCountingNothing = """
        ajinomoto, monosodium glutamate, chinese salt, accent seasoning, aromat, vegeta, umami seasoning, umami powder
        mushroom seasoning, mushroom powder, porcini powder, truffle seasoning, beau monde, glutamato monosodico
        salt substitute, nosalt, nu salt
        ice cream salt, rock salt for ice cream
        """

    /// Baking spices and flavourings (owner-approved 2026-12-03).
    private static let bakingSpicesCountingNothing = """
        citric acid, food grade citric acid, sour salt, lemon salt, tartaric acid, lime powder, tatri, acido citrico
        sal de limon
        eno, eno fruit salt, fruit salt, xantham gum, guar gum, calcium chloride, alum, baker's ammonia, rennet
        liquid rennet, goma xantana, pastilla de cuajo, cuajo liquido
        rose water, rosewater, edible rose water, gulab jal, rose essence, rose extract, orange blossom water
        orange flower water, lavender extract, agua de rosas, agua de azahar, agua de flor de azahar, blossom water
        rose petal, dried rose petal, dried rosebud, rose powder, lavender, culinary lavender, dried lavender
        lavender flower, lavender bud, edible flower, cornflower petal, butterfly pea flower, petalo de rosa, lavanda
        flor comestible
        food coloring, food color, food colouring, food colour, gel food coloring, gel food color, red food coloring
        green food coloring, blue food coloring, yellow food coloring, pink food coloring, food dye, blue spirulina
        colorante alimentario, colorante alimenticio, colorante vegetal
        pandan extract, pandan essence, pandan paste, pandan flavoring, pandan flavouring
        ube extract, ube flavoring, ube flavouring, ube essence, pandan powder, extracto de ube, extracto de pandan
        dried tangerine peel, tangerine peel, dried mandarin peel, dried orange peel, dried lemon peel, dried orange zest
        dried lemon zest, orange peel powder, lemon peel powder, chenpi, chen pi, cascara de naranja seca
        liquid smoke, humo liquido, hickory liquid smoke, mesquite liquid smoke, liquid smoke flavoring
        hickory smoke powder, hickory smoke
        almond extract, pure almond extract, almond essence, almond flavoring, coconut extract, rum extract, maple extract
        butter extract, banana extract, strawberry extract, cake batter extract, extracto de almendra, esencia de almendra
        tonka bean
        angostura bitters, aromatic bitters, peychaud's bitters, chocolate bitters, cocktail bitter
        mulling spice, mulling spice bag, mulling spice sachet, mulled spice, mulled wine spice, mulled wine spice bag
        mulled cider spice
        apple pie spice, apple pie spice mix, gingerbread spice, gingerbread spice mix, lebkuchen spice, speculaas spice
        speculoos spice, baking spice, baking spice blend, british mixed spice, ground mixed spice
        vanilla pod, whole vanilla bean, vanilla bean seed, vanilla seed, vanilla stick, vanilla bean powder, ground vanilla
        ground vanilla bean, vaina de vainilla, rama de vainilla, semilla de vainilla
        peppermint extract, pure peppermint extract, peppermint essence, peppermint flavoring, peppermint oil
        food grade peppermint oil, mint extract, mint essence, spearmint extract, extracto de menta, esencia de menta
        lemon extract, pure lemon extract, lemon essence, lemon flavoring, lemon flavouring, lemon emulsion, lime extract
        extracto de limon, esencia de limon, aroma de limon
        orange extract, pure orange extract, orange essence, orange flavoring, orange emulsion, fiori di sicilia
        extracto de naranja, esencia de naranja, aroma de naranja
        candy oil, flavor oil, flavoring oil, lorann oil, candy flavoring, flavor drop, flavour drop, flavdrop, cinnamon oil
        clove oil, anise oil, flavdrops
        edible glitter, luster dust, lustre dust, edible gold leaf, edible gold, gold leaf, edible silver leaf, silver leaf
        varak, vark, purpurina comestible
        citrus acid, ascorbic acid, vitamin c powder, malic acid, lactic acid, sodium citrate, acido ascorbico
        citrato de sodio
        ceremonial matcha, culinary matcha, matcha green tea powder, green tea powder, hojicha powder, matcha en polvo
        lime twist, grapefruit twist, lime peel strip, grapefruit peel strip
        """

    /// Every word of the list. Built when first asked for.
    static let spices: [String] = [
        peppersCountingNothing, southAsianCountingNothing, middleEasternAndAfricanCountingNothing, eastAsianCountingNothing,
        latinCountingNothing, herbsCountingNothing, blendsAndRubsCountingNothing, driedVegetablesCountingNothing, saltsCountingNothing, bakingSpicesCountingNothing
    ].flatMap { $0.split(separator: "\n") }.flatMap { $0.components(separatedBy: ", ") }
}
