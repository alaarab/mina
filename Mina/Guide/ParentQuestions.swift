import Foundation

/// What parents ask their pediatrician that the rest of the Guide leaves open, twenty-four answers behind one
/// card. Which questions those are comes from what the AAP and the CDC put in front of parents: Ask the
/// Pediatrician, the symptom checker, the pages for each age and the CDC's for parents of children up to 3.
///
/// The words of those pages stand above each line. Where two of them differ it is the more careful one, and the
/// other is named beside it. Nothing here says what she has, and every answer ends with when to call. Pure, so it's tested.
enum ParentQuestions {
    static let title = "Questions parents ask"

    struct Question: Identifiable {
        let id: String
        /// As a parent would put it.
        let title: String
        /// A word or two for the card.
        let topic: String
        /// Whole months of age: from the first up to, but not with, the last.
        let months: Range<Int>
        let written: [Line]
        let sources: [(title: String, url: String)]

        func lines(months: Int, in region: HelpRegion) -> [String] { written.filter { $0.months.contains(months) }.map { region.text($0.text) } }
    }

    struct Line {
        let text: String
        var months = anyAge
    }

    /// The pages without an age of their own speak of children, and of cold medicine up to 6 years.
    static let anyAge = 0..<72

    /// For her age. When it gets too much for a parent comes first, then her crying, then what is asked for only a few months, then what is asked for years.
    static func at(months: Int) -> [Question] {
        let fitting = all.filter { $0.months.contains(months) }
        /// The first number that differs decides.
        func place(_ offset: Int, _ question: Question) -> (Int, Int, Int) { (question.id == tooMuch.id ? 0 : question.id == calming.id ? 1 : 2, question.months.count, offset) }
        return fitting.enumerated().sorted { place($0.offset, $0.element) < place($1.offset, $1.element) }.map(\.element)
    }

    /// "Crying, cradle cap, diaper rash and more"
    static func detail(months: Int) -> String {
        let topics = at(months: months).filter { $0.id != tooMuch.id }.prefix(3).map(\.topic).joined(separator: ", ")
        return topics.prefix(1).uppercased() + topics.dropFirst() + " and more"
    }

    static let all = [tooMuch, calming, outside, shots, cold, constipation, diaperRash, cradleCap, teething, tantrums, picky, toilet,
                      diarrhea, temperature, pacifier, eyes, thrush, flatHead, separation, visitors,
                      nightTerrors, toothbrushing, daycareCold, drinks]

    // MARK: Safety first

    static let tooMuch = Question(id: "too-much", title: "What if I can't take the crying any more?", topic: "too much crying", months: anyAge, written: [
        // "It is normal to feel upset, frustrated, or even angry"; "Place your baby in a safe place, such as crib or playpen without blankets and stuffed animals; leave the room" (AAP: calming a
        // fussy baby); "lay the baby on their back in the crib or another safe place and leave the room for a few minutes" (AAP: colic)
        Line(text: "Feeling angry or worn out is normal. Lay her on her back in her crib, with nothing else in it, and leave the room.", months: 0..<12),
        Line(text: "Feeling angry or worn out is normal. Put her somewhere safe, such as her crib, and leave the room.", months: 12..<72),
        // "it is never safe to shake, throw, hit, slam or jerk any child" (AAP: abusive head trauma); "Shaking an infant hard can cause blindness, brain damage or even death." (AAP: colic);
        // "Anyone who cares for your children, including parents, child care providers … should know about the dangers of shaking or striking a baby's head." (AAP: abusive head trauma)
        Line(text: "Never shake, throw or hit her, however bad it gets. Shaking can blind her, damage her brain or kill her. Tell everyone who looks after her never to shake her."),
        // "Take a deep breath and count to 10."; "Call a friend or family member for emotional support."; "do not pick them up until you feel you have calmed down" (AAP: abusive head trauma);
        // "Continue to check on the baby every five to 10 minutes." (CDC: abusive head trauma). The AAP's pages say after 10 to 15.
        // "have a family member or a friend look after the baby"; "Even an hour or two away" (AAP: colic)
        Line(text: "Breathe, count to 10, call someone. Look in on her every 5 to 10 minutes, and go back to her once you are calm. Let someone else take over, even for an hour."),
        // The first is the Guide's own, under "Looking after you helps her". "Vomiting", "Seizures", "Decreased alertness", "Coma (unable to be awakened)", "Trouble breathing" (AAP: abusive head trauma)
        Line(text: "If you might hurt her or yourself, call 911 now. Also if she has been shaken or hit and vomits, has trouble breathing, has a seizure or is hard to wake."),
        // No page found says in so many words where a shaken baby who seems well is to be seen, or how fast. A brain scan is called for by what happened alone, "e.g., reported shaking or impact,
        // particularly in infants", and a CT comes first (Canadian Paediatric Society, read in its French version, PMC12208362). "Of 169 neurologically normal infants evaluated for abuse, occult
        // head injury was identified in 6.5 %", bleeding in the head among them (study: hurt without a sign). So today, and not the "urgent visit" of the AAP's page on child abuse in general.
        Line(text: "If she has been shaken or hit, she must be seen today even if she seems well: she can be bleeding inside. Call her pediatrician now, and go to the emergency department if they can't see her today."),
    ], sources: [
        ("AAP: abusive head trauma", aap + "safety-prevention/at-home/Pages/Abusive-Head-Trauma-Shaken-Baby-Syndrome.aspx"),
        ("CDC: abusive head trauma", "https://www.cdc.gov/child-abuse-neglect/about/about-abusive-head-trauma.html"),
        ("AAP: calming a fussy baby", calmingPage), ("AAP: colic", colicPage),
        ("Canadian Paediatric Society: head injury", pmc + "PMC12402887/"), ("Study: hurt without a sign", pmc + "PMC7276264/"),
    ])

    static let calming = Question(id: "calming", title: "How do I calm her when she keeps crying?", topic: "crying", months: 0..<6, written: [
        // "If they're cold and hungry and their diaper is wet, warm them up, change their diaper and then feed them."; "Perhaps a strand of hair is caught around a finger or toe."
        // (AAP: responding to cries); "Cold or hot."; "Burp" (AAP: calming a fussy baby)
        Line(text: "First what she may need: milk, a burp, a clean diaper, a layer more or less. Look for a hair wound around a finger or toe."),
        // "Rocking"; "Singing or talking"; "Walking them in your arms, a stroller or a carriage"; "Warm baths (most babies like this, but not all)" (AAP: responding to cries); "a white noise device,
        // the humming sound of a fan"; "offer the pacifier" (AAP: calming a fussy baby). When swaddling ends is `Guidance.stopSwaddling`.
        Line(text: "Then rock her, walk with her, sing, or run a fan or white noise. A pacifier or a warm bath helps some babies, and so does a swaddle, until she tries to roll."),
        // "usually peaks at about 3 hours a day by 6 weeks old"; "then declines to 1 or 2 hours a day by 3 to 4 months of age"; "it can last until 6 months of age" (AAP: colic);
        // "You cannot spoil a young baby with attention" (AAP: responding to cries)
        Line(text: "Fussing peaks at about 3 hours a day at 6 weeks, mostly in the evening, and eases by 3 to 4 months. You can't spoil her by going to her."),
        // "Burp your baby during, as well as after, each feeding."; "laying your baby flat on their back and moving their legs in a bicycling motion" (AAP: gas); "“gas drops” (simethicone) or “gripe
        // water” (any number of ingredients), but research has never shown these products to work" (AAP: responding to cries). AAP: gas has "usually no harm in trying them".
        Line(text: "For gas, burp her during and after feeds, and move her legs as if on a bicycle. Gas drops and gripe water have never been shown to work."),
        // "Check your baby's temperature." (AAP: calming a fussy baby); "First, of course, consult your pediatrician to make sure that the crying is not related to any serious medical condition" (AAP:
        // colic). When to call now is the Guide's own list, under "When to get help"; from 3 months on it gives a fever by itself 24 hours.
        Line(text: "Take her temperature, and ask her pediatrician about colic: something else can be behind it. Call now if nothing settles her for more than 2 hours, if the cry sounds unlike her, or if she has a fever, vomits forcefully or refuses two feeds."),
    ], sources: [
        ("AAP: responding to cries", aap + "ages-stages/baby/crying-colic/Pages/Responding-to-Your-Babys-Cries.aspx"),
        ("AAP: calming a fussy baby", calmingPage), ("AAP: colic", colicPage),
        ("AAP: gas", aap + "ages-stages/baby/diapers-clothing/Pages/Breaking-Up-Gas.aspx"),
    ])

    static let outside = Question(id: "sun-heat-water", title: "What keeps her safe in sun, heat and water?", topic: "sun, heat and water", months: anyAge, written: [
        // "Babies younger than 6 months should be kept out of direct and indirect sunlight entirely because of the risk of heat stroke."; "lightweight long sleeve clothing, long pants and wide brimmed
        // hats" (AAP: sunburn). "Sunscreen is not recommended for babies who are 6 months old or younger." (CDC: sun safety). The AAP's page has it from 6 months.
        Line(text: "Keep her out of the sun: shade, light long sleeves and a hat with a wide brim. No sunscreen until she is past 6 months.", months: 0..<7),
        // "Avoid having a baby outside between 10 a.m. and 4 p.m."; "sun protection factor (SPF) of at least 15"; "Apply sunscreen 15 to 30 minutes before going outdoors."; "Reapply sunscreen every
        // 90 minutes to 2 hours, particularly if a baby goes into the water." (AAP: sunburn)
        Line(text: "Stay out of the sun from 10 a.m. to 4 p.m. Shade, long sleeves and a hat, and mineral sunscreen (SPF 15 or more) on the rest, 15 to 30 minutes before you go out and again every 90 minutes.", months: 7..<72),
        // "loose, lightweight, light-colored clothing"; "Make sure they're drinking plenty of fluids."; "Never leave infants or children in a parked car, even if the windows are open."; "can rise almost
        // 20 degrees Fahrenheit within the first 10 minutes" (CDC: heat and children)
        Line(text: "On hot days, light, loose clothes and her usual drinks more often. Never leave her in a parked car, even with a window open: in 10 minutes it can be 20°F (11°C) hotter in there."),
        // "Never leave a baby alone in the bath, even for an instant."; "keep a hand on your baby at all times"; "you must take the baby with you" (AAP: bathing)
        Line(text: "Never leave her alone in the bath, not even for an instant. Keep a hand on her, and if you have to go, take her along.", months: 0..<12),
        // "supervise closely and constantly when children are in or near water (including bathtubs)" (CDC: drowning)
        Line(text: "Never leave her alone in the bath, not even for an instant, and watch her all the time near any water.", months: 12..<72),
        // Under "Call 911 Now": "Hard to wake up or can't wake up", "Acts or talks confused", "Seizure occurred", "Signs of shock (very weak or gray, cool skin)"; under "Go to ER Now": "Fever higher than
        // 104° F (40° C)" (AAP: heat); "A severe sunburn in a baby is a medical emergency and needs care right away." (AAP: sunburn)
        Line(text: "After the heat, hard to wake, confused, a seizure, or gray, cool skin: call 911. Over 104°F (40°C), or a bad sunburn: emergency department now."),
    ], sources: [
        ("AAP: sunburn", aap + "ages-stages/baby/bathing-skin-care/Pages/Baby-Sunburn-Prevention.aspx"),
        ("CDC: sun safety", "https://www.cdc.gov/skin-cancer/sun-safety/index.html"),
        ("CDC: heat and children", "https://www.cdc.gov/heat-health/risk-factors/infants-and-children.html"),
        ("AAP: heat", checker + "Heat+Exposure+and+Reactions"),
        ("AAP: bathing", aap + "ages-stages/baby/bathing-skin-care/Pages/Bathing-Your-Newborn.aspx"),
        ("CDC: drowning", "https://www.cdc.gov/drowning/prevention/index.html"),
    ])

    // MARK: When she isn't well

    static let shots = Question(id: "after-shots", title: "What is normal after her shots?", topic: "shots", months: anyAge, written: [
        // "Pain, redness and swelling are normal where the shot was given."; "mild fussiness, crying and restless sleep"; "Some children sleep more than usual. A decreased appetite"; "Most of these
        // symptoms will only last 2 or 3 days."; "Fever with most vaccines begins within 12 hours and lasts 1 to 2 days." (AAP: vaccine reactions)
        Line(text: "A sore, red spot, fussing, more sleep and less appetite are common, and pass in 2 to 3 days. A fever starts within a day and lasts 1 to 2 days."),
        // "With the MMR and chickenpox shots, fever and rash can occur. These symptoms start later. They usually begin between 1 and 4 weeks." (AAP: vaccine reactions)
        Line(text: "After the MMR and chickenpox shots, a fever or a rash can also come 1 to 4 weeks later.", months: 12..<72),
        // "Hold and cuddle your child."; "Offer liquids more often."; "a cool, damp cloth"; "Ask your child's doctor if you can give your child a non-aspirin pain reliever." (CDC: before, during and
        // after shots). The AAP's page has a warm cloth first: "May apply cold if you prefer, but avoid ice."; "do NOT give your baby any fever medicine before being seen", under 12 weeks
        Line(text: "Hold her, offer milk more often, and lay a cool, damp cloth on the spot. No ice. Ask her pediatrician before you give any medicine.", months: 0..<12),
        Line(text: "Hold her, offer drinks more often, and lay a cool, damp cloth on the spot. No ice. Ask her pediatrician before you give any medicine.", months: 12..<72),
        // "Fever in baby less than 12 weeks old." and "Crying nonstop lasts more than 3 hours", under "Call Doctor or Seek Care Now" (AAP: vaccine reactions). The Guide has 3 months, and 2 hours for any crying.
        Line(text: "Under 3 months, a fever of 100.4°F (38°C) or higher is never put down to the shots: call right away, day or night, and give no fever medicine before she's been seen.", months: 0..<3),
        // "Trouble breathing or swallowing", "Not moving or very weak", "Can't wake up"; "Fever higher than 104° F (40° C)"; "Rotavirus vaccine followed by vomiting or severe crying"; "Fever lasts more
        // than 3 days"; "Redness around the shot becomes larger and more painful to touch after 3 days" (AAP: vaccine reactions)
        Line(text: "Trouble breathing or swallowing, very weak, or can't be woken: call 911. Call her pediatrician now if she cries nonstop for more than 2 hours, or vomits after the rotavirus vaccine.", months: 0..<12),
        Line(text: "Trouble breathing or swallowing, very weak, or can't be woken: call 911. Over 104°F (40°C), or nonstop crying for more than 2 hours: call her pediatrician now. A fever for over 3 days, or redness that still grows then: call within a day.", months: 12..<72),
        // From 3 to 6 months it is `Guidance.feverFromThreeMonths`, whatever the fever is from.
        Line(text: "Over 104°F (40°C): call her pediatrician now too. Any fever from 3 to 6 months, one for over 3 days, or redness that still grows then: call within a day.", months: 3..<12),
    ], sources: [
        ("AAP: vaccine reactions", checker + "Immunization+Reactions"),
        ("CDC: before, during and after shots", "https://www.cdc.gov/vaccines-children/before-during-after-shots/index.html"),
    ])

    static let cold = Question(id: "cold", title: "What helps a stuffy nose or a cough?", topic: "colds", months: anyAge, written: [
        // "Step 1: put 1 drop in each nostril. Step 2: suction each nostril out while closing off the other nostril."; "Limit to no more than 4 times per day. Before breast or bottle feedings are a good time." (AAP: colds)
        Line(text: "Put 1 drop of saline in each nostril, then suction one side while you close the other. Before a feed is a good time, up to 4 times a day.", months: 0..<12),
        // "put 3 drops in each nostril. If under 1 year old, use 1 drop"; "Teach your child how to blow the nose at age 2 or 3." (AAP: colds from 1 year)
        Line(text: "Put 3 drops of saline in each nostril, then suction one side while you close the other. From about 2 she can learn to blow her nose.", months: 12..<72),
        // "Don't give any drugstore cold or cough medicines to young children. They are not approved by the FDA under 6 years. Reasons: not safe and can cause serious side effects. Also, they are not
        // helpful." (AAP: colds). Honey is `Guidance.honey`.
        Line(text: "No cold or cough medicine before she is 6: it isn't safe and doesn't help. No honey before her first birthday.", months: 0..<12),
        // "For children over 1 year old, give honey ½ to 1 teaspoon (2 to 5 mL). Caution: do not use honey until 1 year old."; "Avoid cough drops before 6 years. Reason: risk of choking." (AAP: colds from 1 year)
        Line(text: "No cold or cough medicine before she is 6: it isn't safe and doesn't help. No cough drops either: she could choke. Half to 1 teaspoon (2 to 5 ml) of honey can ease a cough.", months: 12..<72),
        // "Try to get your child to drink extra formula or breastmilk."; "If the air in your home is dry, use a humidifier." (AAP: colds); "May need to feed smaller amounts at a time."; "Tobacco smoke
        // makes coughs much worse."; "Viral coughs last for 2 to 3 weeks." (AAP: cough); "The normal cold lasts about 2 weeks."; "at least 6 colds a year" (AAP: colds)
        Line(text: "Offer milk more often, in smaller amounts. A humidifier helps in dry air; smoke makes a cough much worse.", months: 0..<12),
        Line(text: "Offer drinks more often. A humidifier helps in dry air; smoke makes a cough much worse.", months: 12..<72),
        Line(text: "A cold lasts about 2 weeks and the cough up to 3. Six colds a year are normal."),
        // Under "Call Doctor or Seek Care Now": "Wheezing", "Breathing is much faster than normal", "Milk amount taken is less than half of normal", "Fever in baby less than 12 weeks old";
        // "Age less than 6 months old", under "Contact Doctor Within 24 Hours"; "Earache or ear drainage", "Fever lasts more than 3 days" (AAP: colds). "Ribs are pulling in" is "Go to ER Now" there and 911 in the Guide.
        Line(text: "Trouble breathing, ribs pulling in, or blue or gray lips: call 911. Fast breathing, wheezing, less than half her usual milk, or any fever under 3 months: call her pediatrician now. Any other cold under 6 months: call within a day.", months: 0..<6),
        Line(text: "Trouble breathing, ribs pulling in, or blue or gray lips: call 911. Fast breathing, wheezing, or less than half her usual milk: call her pediatrician now. An earache, or a fever for over 3 days: call within a day.", months: 6..<12),
        Line(text: "Trouble breathing, ribs pulling in, or blue or gray lips: call 911. Fast breathing or wheezing: call her pediatrician now. An earache, or a fever for over 3 days: call within a day.", months: 12..<72),
    ], sources: [
        ("AAP: colds", checker + "Colds+(0-12+Months)"), ("AAP: cough", checker + "Cough+(0-12+Months)"), ("AAP: colds from 1 year", checker + "Colds"),
    ])

    static let constipation = Question(id: "constipation", title: "Is she constipated?", topic: "constipation", months: anyAge, written: [
        // "Breastfed and Over 1 Month Old. Stools every 4-7 days that are soft, large and pain-free can be normal."; "Grunting or straining while pushing out a stool is normal in young babies."; "Babies
        // also become red in the face" (AAP: constipation)
        Line(text: "Straining, grunting and a red face are normal in babies. So are 4 to 7 days without a stool after her first month, if she's breastfed and it comes out soft.", months: 0..<12),
        // "Can't pass a stool or pain when passing a stool"; "Can't pass a stool after straining or pushing longer than 10 minutes" (AAP: constipation); "Are my baby's stools unusually hard"
        // (AAP: baby constipation)
        Line(text: "Signs of it are hard stools, pain, or more than 10 minutes of straining with nothing to show for it."),
        // "Help your baby by holding the knees against the chest." (AAP: constipation). Juice "is not recommended for babies under a year of age", but for this, from one month on, "you can give 1 ounce
        // a day for every month of life" (AAP: baby constipation). The CDC has none before 12 months, and the Guide says "unless her pediatrician has told you to".
        Line(text: "Hold her knees against her chest: that is like squatting. No juice, water or medicine for it unless her pediatrician says so.", months: 0..<6),
        // "add those high in fiber. Do this twice a day. Examples are peas, beans, apricots, prunes, peaches, pears, or plums." (AAP: constipation)
        Line(text: "Hold her knees against her chest, and twice a day give her peas, beans, prunes, pears, peaches or plums, soft or pureed. Ask her pediatrician before juice or any medicine.", months: 6..<12),
        // "Offer these foods 3 or more times per day."; "Increase whole grain foods."; "Limit milk products (milk, ice cream, cheese, yogurt) to 3 servings per day."; "Put your child back in diapers or
        // pull-ups for a short time."; "never force your child to sit on the potty" (AAP: constipation)
        Line(text: "Fruit, vegetables or beans 3 times a day, whole grains, enough to drink, and no more than 3 servings of milk, cheese and yogurt.", months: 12..<72),
        Line(text: "If she holds it back, stop potty training for a while, and never force her to sit.", months: 18..<72),
        // Under "Call Doctor or Seek Care Now": "Age less than 1 month old and breastfed", "Vomits 2 or more times and stomach looks more swollen than normal"; "Vomiting bile (green color)", under "Go to ER Now"; under
        // "Contact Doctor Within 24 Hours": "Age less than 2 months. Exception: normal straining and grunting.", "Bleeding from anus" (AAP: constipation)
        Line(text: "In her first 2 months, call her pediatrician about it within a day, and now if she's breastfed and under a month old. Vomiting with a swollen belly: call now. Green vomit: emergency department now.", months: 0..<2),
        Line(text: "Call her pediatrician about blood, or if a week of this changes nothing. Vomiting with a swollen belly, or pain for over an hour: call now. Green vomit: emergency department now.", months: 2..<72),
    ], sources: [
        ("AAP: constipation", checker + "Constipation"),
        ("AAP: baby constipation", aap + "ages-stages/baby/diapers-clothing/Pages/Infant-Constipation.aspx"),
    ])

    static let diaperRash = Question(id: "diaper-rash", title: "What helps against diaper rash?", topic: "diaper rash", months: 0..<36, written: [
        // "Change diapers more often to prevent skin contact with stool."; "Rinse the baby's skin with lots of warm water during each diaper change. Wash with a mild soap (such as Dove) only after stools. … Do not use
        // diaper wipes." (AAP: diaper rash)
        Line(text: "Change her more often, and right after she poops. Rinse with plenty of warm water instead of wipes, with a little mild soap only after a stool."),
        // "Expose the bottom to air as much as possible. Attach the diaper loosely at the waist" (AAP: diaper rash)
        Line(text: "Let air get to it as often as you can, and close the diaper loosely."),
        // "If your child has diarrhea and a rash around the anus, use a protective ointment. Examples are Vaseline or Desitin."; "wash off the skin before putting it on" (AAP: diaper rash)
        Line(text: "With diarrhea, put petroleum jelly or zinc ointment on clean skin."),
        // "Most diaper rashes respond to 3 days of warm water cleansing and air exposure. If you've tried this or the rash is bright red, suspect a yeast infection. Buy an anti-yeast cream" (AAP: diaper rash)
        Line(text: "Bright red, or no better after 3 days of this: ask her pediatrician whether it needs a cream against yeast."),
        // Under "Call Doctor or Seek Care Now": "Bright red skin that peels off in sheets", "Fever and looks infected (spreading redness)", "Age less than 1 month old with tiny water blisters or pimples in a group"; under "Contact
        // Doctor Within 24 Hours": "Any pimples, blisters, boils, yellow scabs, or open sores" (AAP: diaper rash)
        Line(text: "Skin peeling off in sheets, a fever with spreading redness, or, in her first month, blisters, pimples or scabs: call her pediatrician now. Later, blisters, pimples, scabs or open sores: within a day."),
    ], sources: [("AAP: diaper rash", checker + "Diaper+Rash")])

    static let cradleCap = Question(id: "cradle-cap", title: "What can I do about cradle cap?", topic: "cradle cap", months: 0..<12, written: [
        // "70% of three-month-olds have cradle cap"; "rarely itchy or uncomfortable"; "You don't need to treat cradle cap."; "usually goes away by itself within weeks or months" (AAP: cradle cap)
        Line(text: "Greasy, yellowish scales on her scalp are very common, rarely itch and go away by themselves within weeks or months."),
        // "Every other day is helpful for most babies."; "Use a mild baby shampoo."; "gentle massage, a soft brush or a baby comb"; "don't scratch or pick at the scales" (AAP: cradle cap)
        Line(text: "To loosen them, wash her hair every other day with a mild baby shampoo and rub gently or use a soft brush. Don't scratch or pick."),
        // "apply a little mineral oil, coconut oil or petroleum jelly. Let it sit overnight" (AAP: cradle cap)
        Line(text: "For tough ones, leave a little mineral oil or petroleum jelly on overnight, then wash."),
        // "See your pediatrician if the cradle cap becomes crusted, weepy or has pus bumps."; "The rash has an odor"; "in pain or discomfort"; "oozing fluid or bleeding"; "looks swollen"; "A rash in other places besides
        // the scalp, especially if it's severe" (AAP: cradle cap)
        Line(text: "Call her pediatrician if it weeps, crusts, bleeds, smells, swells or hurts her, or if she has a rash in other places too."),
    ], sources: [("AAP: cradle cap", aap + "ages-stages/baby/bathing-skin-care/Pages/Cradle-Cap.aspx")])

    static let teething = Question(id: "teething", title: "What helps with teething?", topic: "teething", months: 4..<36, written: [
        // "Rub it with your clean finger for 2 minutes."; "Offer a teething ring, pacifier or wet washcloth that has been chilled. Chill these items in the fridge. Do not use items frozen in the freezer." (AAP: teething).
        // An older page of the AAP's has a wet washcloth in the freezer for 15 to 30 minutes.
        Line(text: "Rub her gum with a clean finger for 2 minutes, or give her a teething ring or a wet washcloth from the fridge, not the freezer."),
        // "reports of children choking on beads that break off and an 18-month-old being strangled to death by an amber necklace during a nap" (AAP: teething necklaces); "Teething Gels: Do Not Use"; "It can be very harmful if
        // used during the first 2 years of life." (AAP: teething)
        Line(text: "No teething necklaces or bracelets: children have choked on the beads, and one was strangled. No numbing gels: benzocaine can do serious harm."),
        // "Teething does not cause fever, diarrhea, diaper rash or runny nose. It does not cause a lot of crying."; "Blaming teething for fevers can lead to a delay in seeking care for infections." (AAP: teething)
        Line(text: "Teething makes her drool, chew and fuss a little. It doesn't cause a fever, diarrhea or a lot of crying: with any of those, call her pediatrician."),
    ], sources: [
        ("AAP: teething", checker + "Teething"),
        ("AAP: teething necklaces", aap + "ages-stages/baby/teething-tooth-care/Pages/Amber-Teething-Necklaces.aspx"),
    ])

    // MARK: Growing up

    static let tantrums = Question(id: "tantrums", title: "How do I handle tantrums, hitting and biting?", topic: "tantrums", months: 12..<48, written: [
        // "Tantrums are a normal part of development. They happen most between ages 1 and 3 years"; "offer small, directed choices with options rather than yes/no questions"; "Create distraction. Move to a new room.";
        // "Do your best to remain calm." (AAP: tantrums)
        Line(text: "Tantrums are normal, most of all between 1 and 3. Stay calm, and offer her something else to do or two things to choose from."),
        // "If your child is hitting or biting, stop it immediately and make sure that you let them know that it's absolutely not acceptable by moving their body out of a situation" (AAP: tantrums);
        // "teach them not to kick, hit, or bite when they are angry, but instead to express their feelings through words"; "“We don't hurt each other.”" (AAP: hitting and biting)
        Line(text: "Stop hitting, biting and kicking at once. Say “We don't hurt each other,” move her away, and help her say what she feels."),
        // "Provide specific praise in successful moments."; "If tantrums peak when your child is hungry, have a healthy snack with you"; "prioritize sleep/nap time" (AAP: tantrums)
        Line(text: "Praise what she does well, and say what it was. If she's worst when hungry or tired, bring a snack and keep her naps."),
        // "The AAP recommends that parents do not use spanking, hitting, slapping, threatening, insulting, humiliating, or shaming."; "makes it more, not less, likely that children will be defiant and aggressive in the
        // future" (AAP: spanking)
        Line(text: "Don't spank, threaten or shame her. Children who are hit become more aggressive, not less."),
        // "If your child seems to be unusually aggressive for longer than a few weeks, and you cannot cope with their behavior on your own, consult your pediatrician."; "Physical injury to themselves or others"
        // (AAP: hitting and biting)
        Line(text: "Call her pediatrician if she hurts herself or others, if it goes on for more than a few weeks, or if you can't cope with it."),
    ], sources: [
        ("AAP: tantrums", aap + "family-life/family-dynamics/communication-discipline/Pages/Temper-Tantrums.aspx"),
        ("AAP: hitting and biting", aap + "ages-stages/toddler/Pages/Aggressive-Behavior.aspx"),
        ("AAP: spanking", aap + "family-life/family-dynamics/communication-discipline/Pages/Where-We-Stand-Spanking.aspx"),
    ])

    static let picky = Question(id: "picky-eating", title: "What if she won't eat what I make?", topic: "picky eating", months: 12..<60, written: [
        // "selective eating is normal and usually short-lived"; "Let your child to choose what and how much to eat from what's offered."; "Resist the urge to force a child to eat" (AAP: picky eaters)
        Line(text: "Being picky is normal at this age, and usually passes. You decide what is on the table, she decides what of it she eats, and how much. Don't make her."),
        // "avoid offering separate meals or snacks if they refuse to eat. Include at least one food at meals and snacks that the child likes." (AAP: picky eaters)
        Line(text: "Put one food she likes with the others, and don't cook her something else."),
        // "It can take children 15-20 tries to like a new food." (AAP: picky eaters); "It may take 8 to 10 exposures" (CDC: picky eaters)
        Line(text: "Offer what she refused again another day. It can take 8 to 20 tries before she likes it."),
        // "Follow regular and structured meal and snack times. Make it a rule that kids sit at the table to eat free of distractions and devices."; "eat family meals together" (AAP: picky eaters).
        // How much milk is the Guide's: "Milk is low in iron and can make children feel full" (AAP: iron and anemia)
        Line(text: "Eat together, at the table, at set times and without screens. More than 24 oz (720 ml) of milk a day leaves less room for foods with iron."),
        // "Talk with your child's pediatrician if you have any questions about their diet and health." (AAP: picky eaters); dehydration is under "When to get help"
        Line(text: "Ask her pediatrician if you worry about what she eats or how she grows. If she won't drink either and hasn't peed in more than 8 hours: call now."),
    ], sources: [
        ("AAP: picky eaters", aap + "tips-tools/ask-the-pediatrician/Pages/How-Do-I-Help-My-Picky-Eater-Try-More-Foods.aspx"),
        ("CDC: picky eaters", "https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/picky-eaters.html"),
    ])

    static let toilet = Question(id: "potty", title: "When and how do we start potty training?", topic: "potty training", months: 18..<60, written: [
        // "The average age toilet training begins in the United States is between 2 and 3 years of age."; "Is dry at least 2 hours at a time during the day"; "Shows signs they are about to pee or poop"; "Can follow simple
        // instructions"; "Can walk to and from the bathroom and help undress themselves" (AAP: potty training)
        Line(text: "Most children start between 2 and 3. She's ready when she stays dry for 2 hours, shows that she has to go, follows simple instructions, and can walk there and help with her pants."),
        // "Children's feet should be able to reach the floor."; "seating your children onto the potty-chair first thing in the morning"; "wipe thoroughly from front to back" (AAP: potty training)
        Line(text: "Use a potty that lets her feet reach the floor, at the same times each day, first thing in the morning. Wipe from front to back, then wash hands."),
        // "Avoid treats and punishments."; "power struggles, begging, pleading, rewarding, and punishing keep children from managing their own toileting"; put on hold with a move, a new baby or an illness (AAP: potty training)
        Line(text: "Praise her, without treats or punishment. Wait if there is a new baby, a move or an illness."),
        // "Your first response when this happens should be to have them examined by their pediatrician to be sure the cause is not physical."; "Constipation/painful bowel movements", "Urinary tract infection"; "a new sitter, or starting a child-care"
        // (AAP: accidents again)
        Line(text: "If accidents come back, have her pediatrician look at her first: an infection or constipation can be behind it. Often it's a change at home or in daycare, and passes in days or weeks."),
    ], sources: [
        ("AAP: potty training", aap + "ages-stages/toddler/toilet-training/Pages/the-right-age-to-toilet-train.aspx"), ("AAP: accidents again", aap + "ages-stages/toddler/toilet-training/Pages/Regression.aspx"),
    ])

    // MARK: The second set

    // From the CDC, the National Institutes of Health (NICHD's Safe to Sleep) and the Canadian Paediatric Society's statements in the NIH's library. Pages read December 25, 2026.
    // Fever limits, when to call 911 and two refused feeds are repeated from the Guide, whose sources they have.

    static let diarrhea = Question(id: "diarrhea", title: "What do I do about diarrhea?", topic: "diarrhea", months: anyAge, written: [
        // "A child has diarrhea if there are more bowel movements than usual, and if the stools are less formed and more watery than usual." (Canadian Paediatric Society: diarrhea). The second is the Guide's own.
        Line(text: "Diarrhea is more stools than she usually has, and more watery ones. Breastfed stools are loose and yellow; that's not diarrhea.", months: 0..<6),
        Line(text: "Diarrhea is more stools than she usually has, and more watery ones.", months: 6..<72),
        // "Infants should be offered more frequent breast or bottle feedings, and older children should be given more fluids."; "Full-strength formula usually is tolerated"; "medical practice has often favored
        // beginning feedings with diluted (e.g., half- or quarter-strength) formula … unnecessary" (CDC: treating diarrhea)
        Line(text: "Nurse her or give her the bottle more often than usual. Mix her formula as always, not thinner.", months: 0..<6),
        // "Children receiving semisolid or solid foods should continue to receive their usual diet"; "the BRAT diet is unnecessarily restrictive" (CDC: treating diarrhea)
        Line(text: "Give her usual milk and food, and more to drink. A diet of only bananas, rice, applesauce and toast has too little in it for her.", months: 6..<72),
        // "your child has diarrhea and is less than six months of age", under when to call (Canadian Paediatric Society: diarrhea). The CDC has a rehydration solution at every age, and leaves out that call.
        // In her first month it is a sign of illness, and a call now: `Emergencies`, "newborn".
        Line(text: "In her first month, call her pediatrician now about any diarrhea, and ask whether she needs an oral rehydration solution such as Pedialyte.", months: 0..<1),
        Line(text: "Before 6 months, call her pediatrician about any diarrhea, and ask whether she needs an oral rehydration solution such as Pedialyte.", months: 1..<6),
        // "Give children with diarrhea or vomiting extra fluids, such as Pedialyte or oral rehydration salts." (CDC: dehydration); "limited volumes of ORS (5 mL) are administered every 5 minutes, with a gradual
        // increase"; "Although producing a homemade solution … is possible, serious errors can occur" (CDC: treating diarrhea)
        Line(text: "An oral rehydration solution such as Pedialyte puts back what she loses. If she throws up, give a teaspoon (5 ml) every 5 minutes, then slowly more. Buy it: mixing your own can go wrong.", months: 6..<72),
        // "substantial amounts of carbonated soft drinks, juice, gelatin desserts, and other highly sugared liquids should be avoided"; "Antidiarrheal medications are not recommended for infants and children"
        // (CDC: treating diarrhea)
        Line(text: "No juice, soda or other sweet drinks, which can make it worse, and no medicine to stop it."),
        // "bloody diarrhea, body temperature 38.5°C (>101.3°F), or persistent vomiting"; "irritability or lethargy, markedly decreased urine output, dry mucous membranes … and a sunken fontanelle" (CDC: children
        // who travel); "Diarrhea or vomiting lasting more than 2 days"; "crying without tears" (CDC: dehydration). 911 is the Guide's own, and it calls about any fever.
        Line(text: "Call now if there is blood in it, she has a fever or keeps vomiting, or she is drying out: fewer wet diapers, a dry mouth, no tears, a sunken soft spot. With sunken eyes or lethargy, call 911.", months: 0..<6),
        Line(text: "Call her pediatrician about blood in it, a fever, vomiting that goes on, or more than 2 days of it. Call now if she pees less, has a dry mouth or a sunken soft spot, or cries without tears. With sunken eyes or lethargy, call 911.", months: 6..<24),
        Line(text: "Call her pediatrician about blood in it, a fever, vomiting that goes on, or more than 2 days of it. Call now if she pees less, has a dry mouth or cries without tears. With sunken eyes or lethargy, call 911.", months: 24..<72),
    ], sources: [
        ("CDC: treating diarrhea", cdc + "mmwr/preview/mmwrhtml/rr5216a1.htm"), ("CDC: dehydration", cdc + "salmonella/signs-symptoms/index.html"),
        ("CDC: children who travel", cdc + "yellow-book/hcp/family-travel/traveling-safely-with-infants-and-children.html"), ("Canadian Paediatric Society: diarrhea", pmc + "PMC2791660/"),
    ])

    /// Which way at which age, and what counts as a fever. How deep a thermometer goes and how long it stays is on no page that could be read for this, so it isn't said.
    static let temperature = Question(id: "temperature", title: "How do I take her temperature?", topic: "taking a temperature", months: anyAge, written: [
        // "axillary temperature is recommended by the American Academy of Pediatrics as a screening test for fever in neonates because of the risk of rectal perforation" (Canadian Paediatric Society: temperature)
        Line(text: "In her first month, start under her arm: a thermometer in her bottom (rectal) could injure her. Have her pediatrician's office show you how to do that safely.", months: 0..<1),
        // "Birth to 2 years: Rectal (definitive), Axillary (screening)"; "low sensitivity and specificity in detecting fever", of the armpit; "Rectal perforation has been described" (Canadian Paediatric Society: temperature)
        Line(text: "Until she is 2, the rectal reading, in her bottom, is the exact one. Under her arm is a first check, and can miss a fever.", months: 0..<1),
        Line(text: "Until she is 2, the rectal reading, in her bottom, is the exact one. Under her arm is a first check, and can miss a fever. If you haven't taken it in her bottom before, have her pediatrician's office show you.", months: 1..<24),
        // "the average diameter of the meatus in young children (4 mm at birth, 5 mm at two years of age) can cause complications"; "it can produce an erroneously low reading"
        // (Canadian Paediatric Society: temperature)
        Line(text: "Not in her ear yet: it is so narrow that the reading can come out too low.", months: 0..<24),
        // "Over 2 years to 5 years: Rectal, Tympanic, Axillary"; "it has been found to be the worst estimate of core temperature in children", of the armpit (Canadian Paediatric Society: temperature)
        Line(text: "From 2 years on, an ear thermometer works too. Under her arm is easiest, and the least exact.", months: 24..<60),
        // "Older than 5 years: Oral, Tympanic, Axillary"; "easily influenced by the recent ingestion of food or drink"; "relies on the mouth remaining sealed" (Canadian Paediatric Society: temperature)
        Line(text: "From 5 years on, under her tongue, with her mouth closed and not right after food or a drink, or in her ear. Under her arm is the least exact.", months: 60..<72),
        // The limits and whom to call are the Guide's own: `Guidance.feverUnderThreeMonths`, `armpitFeverUnderThreeMonths`, `feverFromThreeMonths` and `olderCallTheDoctor`. "a temperature of 38°C (100°F) or
        // greater, as measured by a rectal thermometer, represents a fever"; "35.8°C to 38°C", what is normal in the ear, and "35.5°C to 37.5°C (95.9°F to 99.5°F)" in the mouth (Canadian Paediatric Society: temperature)
        Line(text: "A fever is 100.4°F (38°C) or higher in her bottom, or 99°F (37.2°C) or higher under her arm. Before 3 months, call her pediatrician right away, day or night, and give no fever medicine first.", months: 0..<3),
        Line(text: "A fever is 100.4°F (38°C) or higher in her bottom, or 99°F (37.2°C) or higher under her arm. Before 6 months, call her pediatrician within 24 hours; over 104°F (40°C), call now.", months: 3..<6),
        Line(text: "A fever is 100.4°F (38°C) or higher in her bottom, or 99°F (37.2°C) or higher under her arm. Call her pediatrician about it; over 104°F (40°C), call now.", months: 6..<24),
        Line(text: "A fever is 100.4°F (38°C) or higher in her bottom or ear, or 99°F (37.2°C) or higher under her arm. Call her pediatrician about it; over 104°F (40°C), call now.", months: 24..<60),
        Line(text: "A fever is 100.4°F (38°C) or higher in her ear, or over 99.5°F (37.5°C) under her tongue. Call her pediatrician about it; over 104°F (40°C), call now.", months: 60..<72),
    ], sources: [("Canadian Paediatric Society: temperature", pmc + "PMC2819918/")])

    static let pacifier = Question(id: "pacifier", title: "Is a pacifier or her thumb all right?", topic: "pacifiers", months: 0..<60, written: [
        // "Think about giving your baby a pacifier for naps and nighttime sleep to reduce the risk of SIDS. Wait until breastfeeding is well established (often by 3 to 4 weeks)" (NIH: a safe room);
        // "If not breastfeeding, offer baby a pacifier as soon as you like." (NIH: reducing the risk of SIDS); "at nap time and bedtime" (CDC: safe sleep)
        Line(text: "Offer her a pacifier for naps and at night: it lowers the risk of SIDS. If she nurses, wait until that goes well, often after 3 to 4 weeks.", months: 0..<12),
        // "If the pacifier falls out of baby's mouth, you don't need to put it back in."; "don't force baby to take it" (NIH: reducing the risk of SIDS)
        Line(text: "She doesn't have to take it. If it falls out while she sleeps, leave it out.", months: 0..<12),
        // "it is easier to wean a child's sucking habit from a pacifier than from a thumb"; "a sucking habit should stop before the permanent teeth erupt" (Canadian Paediatric Society: pacifiers)
        Line(text: "A pacifier is easier to give up than a thumb. Either habit should end before her adult teeth come.", months: 12..<60),
        // "To reduce the risk of strangulation, choking, and suffocation, do not attach the pacifier to clothing, stuffed toys, blankets, or other items."; "Do not coat the pacifier with anything, such as a
        // sweetened liquid or honey." (NIH: reducing the risk of SIDS); "They advise against putting sugar, honey or corn syrup on a soother"; "a clean, unsweetened one" (Canadian Paediatric Society: pacifiers)
        Line(text: "Never tie it to her clothes, a toy or a blanket: it could strangle or choke her. Keep it clean, with nothing on it: no sugar, honey or syrup."),
        // "Infants and children with chronic or recurrent otitis media should be restricted in their use of a pacifier" (Canadian Paediatric Society: pacifiers)
        Line(text: "If she gets one ear infection after another, use it less, and ask her pediatrician about it."),
    ], sources: [
        ("NIH: reducing the risk of SIDS", nichd + "reduce"), ("NIH: a safe room", nichd + "safe-sleep-environment/room/room_txt_alternative"),
        ("CDC: safe sleep", cdc + "sudden-infant-death/sleep-safely/index.html"), ("Canadian Paediatric Society: pacifiers", pmc + "PMC2791559/"),
    ])

    static let eyes = Question(id: "eyes", title: "What if her eye is red, puffy or gooey?", topic: "sore eyes", months: anyAge, written: [
        // "Newborns with pink eye develop drainage from the eyes within a few days to several weeks after birth. Their eyelids become puffy, red, and tender."; "caused by infection, irritation, or a blocked tear
        // duct"; "The cause of newborn pink eye is often difficult to determine"; "can cause serious health problems for newborns if it's not treated" (CDC: pink eye in newborns)
        Line(text: "This early it can be a blocked tear duct or an irritation, but also an infection that can harm her, and it is often hard to tell which.", months: 0..<3),
        // "Newborns should be seen by a doctor right away if they have pink eye symptoms." (CDC: pink eye in newborns). It says "several weeks"; three months is the more careful reading.
        Line(text: "Call her pediatrician now, so that she is seen right away.", months: 0..<3),
        // "Mild bacterial pink eye may get better without antibiotic treatment"; "usually clears up in 7 to 14 days without treatment", of a virus; "Antibiotics will NOT improve viral pink eye"; "Use cold
        // compresses" (CDC: treating pink eye)
        Line(text: "Pink eye often clears up by itself, within 2 weeks for most. A cold, damp compress can ease it. An antibiotic does nothing if a virus causes it.", months: 3..<72),
        // "wash any discharge from around your eyes several times a day using a clean, wet washcloth or fresh cotton ball"; "Wash your hands after contact with an infected person or items they use."; "Do not share
        // personal items, like pillows, washcloths, towels" (CDC: preventing pink eye)
        Line(text: "Wipe the goo away with a clean, wet washcloth or cotton ball. It spreads easily: wash your hands each time, and give her a towel and washcloth of her own.", months: 3..<72),
        // "If you don't have fever or other symptoms, you may be allowed to return with your doctor's approval. You should not attend if you still have symptoms, and if your work or school activities involve close contact with
        // others." (CDC: pink eye)
        Line(text: "Keep her home from daycare or school while her eye is red or gooey: children are close together there. Ask her pediatrician when she can go back.", months: 3..<72),
        // "See a healthcare provider if you have pink eye along with": "Eye pain", "Light sensitivity", "Intense eye redness", "Symptoms that get worse or do not improve"; "Antibiotics may be necessary … With
        // discharge (pus)" (CDC: treating pink eye)
        Line(text: "Call her pediatrician if there is pus, her eye hurts or is very red, light bothers her, or it gets worse or doesn't get better.", months: 3..<72),
    ], sources: [
        ("CDC: pink eye in newborns", cdc + "conjunctivitis/newborns/index.html"), ("CDC: treating pink eye", cdc + "conjunctivitis/treatment/index.html"),
        ("CDC: preventing pink eye", cdc + "conjunctivitis/prevention/index.html"), ("CDC: pink eye", cdc + "conjunctivitis/about/index.html"),
    ])

    static let thrush = Question(id: "thrush", title: "What are the white patches in her mouth?", topic: "thrush", months: anyAge, written: [
        // "White patches on inner cheeks, tongue, roof of the mouth, and throat." (CDC: thrush)
        Line(text: "White patches on her tongue, inside her cheeks or on the roof of her mouth can be thrush, which comes from a yeast."),
        // "Treatment for most infections include an antifungal oral gel applied inside the mouth for 7-14 days." (CDC: treating thrush)
        Line(text: "A medicine against yeast treats it, most often put inside her mouth for 1 to 2 weeks. Her pediatrician picks which."),
        // "painful swallowing" (CDC: thrush); two feeds is the Guide's own.
        Line(text: "Call her pediatrician if you see them, and now if she refuses two feeds in a row."),
    ], sources: [("CDC: thrush", cdc + "candidiasis/signs-symptoms/index.html"), ("CDC: treating thrush", cdc + "candidiasis/treatment/index.html")])

    static let flatHead = Question(id: "flat-head", title: "What about a flat head, or her soft spot?", topic: "a flat head", months: 0..<12, written: [
        // "Such flat spots are usually not dangerous and typically go away on their own once baby starts sitting up. The flat spots are not linked to long-term problems with head shape." (NIH: back sleeping)
        Line(text: "Flat spots from lying on her back are usually not dangerous, and typically go away once she sits up. She still sleeps on her back."),
        // "Change the direction baby lies in the crib from one week to the next."; "Change the location of baby's crib in the room every few weeks." (NIH: preventing flat spots)
        Line(text: "Each week, lay her down with her head at the other end of the crib, so that she looks the other way."),
        // "Hold baby upright when they are not sleeping"; "Limit the amount of time baby spends in car seats, bouncers, swings, and carriers where their head is against a surface." (NIH: preventing flat spots)
        Line(text: "When she's awake, give her tummy time and hold her upright. Keep her time in car seats, bouncers and swings short."),
        // "Verifying the range of active and passive motion of the neck is important"; "when there is worsening of head shape at an age when PP would be expected to improve" (Canadian Paediatric Society: flat heads);
        // "a sunken fontanelle", under signs of dehydration (CDC: children who travel). A swollen one is on the Guide's list for a newborn.
        Line(text: "Call her pediatrician if the shape gets worse, or she always turns her head the same way. Call now if her soft spot is sunken or swollen."),
    ], sources: [
        ("NIH: back sleeping", nichd + "back-sleeping"), ("NIH: preventing flat spots", nichd + "tummy-time"), ("Canadian Paediatric Society: flat heads", pmc + "PMC3202394/"),
        ("CDC: children who travel", cdc + "yellow-book/hcp/family-travel/traveling-safely-with-infants-and-children.html"),
    ])

    static let separation = Question(id: "separation", title: "Why does she cry when I leave?", topic: "crying when you leave", months: 6..<48, written: [
        // By 9 months: "Is shy, clingy, or fearful around strangers"; "Reacts when you leave (looks, reaches for you, or cries)" (CDC: milestones)
        Line(text: "By 9 months most babies react when you leave, and are shy or clingy around strangers. It's part of growing up.", months: 6..<12),
        // "toddlers can often become very distressed about being away from their parents, even if they are safe and cared for" (CDC: anxiety)
        Line(text: "Toddlers are often very upset about being away from their parents, even where they are safe and looked after.", months: 12..<48),
        // "Say a quick and cheerful goodbye instead of sneaking away so your baby knows you are leaving, even if he cries. He will learn to calm himself and what to expect. Let him know when you return";
        // "Play games, such as peek-a-boo." (CDC: milestones)
        Line(text: "Say a quick, cheerful goodbye instead of sneaking away, even if she cries. She learns to calm herself, and what to expect. Tell her when you're back."),
        // By 3 years: "Calms down within 10 minutes after you leave her, like at a childcare drop off" (CDC: milestones)
        Line(text: "By 3 years most calm down within 10 minutes after you leave, at daycare for example.", months: 24..<48),
        // "persistent or extreme forms of fear and sadness could be due to anxiety or depression" (CDC: anxiety)
        Line(text: "Talk with her pediatrician if her fear is extreme or doesn't ease with time."),
    ], sources: [("CDC: milestones", cdc + "act-early/media/pdfs/2025/10/cdc-milestone-checklists-ltsae-english-508.pdf"), ("CDC: anxiety", cdc + "children-mental-health/about/about-anxiety-and-depression-in-children.html")])

    static let visitors = Question(id: "visitors", title: "Can people visit her in the first weeks?", topic: "visitors", months: 0..<3, written: [
        // "Stay home and away from others … These symptoms can include fever, chills, fatigue, cough, runny nose, and headache" (CDC: when someone is sick), which lets them out again after 24 hours; "Babies younger
        // than 6 months are at high risk of serious flu complications" (CDC: family and caregivers); "usually causes mild, cold-like symptoms in most people, but it is the leading cause of infant hospitalization" (CDC: RSV in babies)
        Line(text: "Yes, if they are well. Anyone with a cough, a runny nose or a fever stays away until it's over: what is a cold for them can make her very ill."),
        // "Anyone who needs the whooping cough or flu vaccines should get them at least two weeks before meeting the baby"; "they do not start getting their own whooping cough vaccines until they are 2 months old";
        // "siblings and parents as the most common sources of whooping cough infection in young infants" (CDC: family and caregivers)
        Line(text: "Whoever is around her should be up to date on whooping cough and flu shots, at least 2 weeks before they meet her. That goes for parents, brothers and sisters most of all."),
        // "practicing hand hygiene before and after handling the newborn", of a hospital's staff (CDC: flu and newborns); "Scrub your hands for at least 20 seconds." (CDC: washing hands)
        Line(text: "Everyone washes their hands with soap for 20 seconds before they hold her."),
        // "Seek medical attention if your child is having difficulty breathing, not drinking enough fluids, or experiencing worsening symptoms."; "Apnea (pauses in breathing for more than 10 seconds)" (CDC: RSV in
        // babies). The fever and 911 are the Guide's own.
        Line(text: "A fever of 100.4°F (38°C) or higher before 3 months: call her pediatrician right away, day or night. Also if she drinks less. Trouble breathing, or pauses in it: call 911."),
    ], sources: [
        ("CDC: family and caregivers", cdc + "vaccines-pregnancy/about/vaccines-family-caregivers.html"), ("CDC: when someone is sick", cdc + "respiratory-viruses/prevention/precautions-when-sick.html"),
        ("CDC: washing hands", cdc + "clean-hands/about/index.html"), ("CDC: flu and newborns", cdc + "flu/hcp/infection-control/peri-post-settings.html"), ("CDC: RSV in babies", cdc + "rsv/infants-young-children/index.html"),
    ])

    // MARK: For a toddler

    // From the AAP's handouts for each visit on www.aap.org, the CDC, and what is in the NIH's library. Pages read December 25, 2026.

    static let nightTerrors = Question(id: "night-terrors", title: "Why does she scream in the night without waking up?", topic: "night terrors", months: 18..<72, written: [
        // "usually starts after 18 months and resolves by 6 years of age"; "typically within the first 2–3 h of sleep onset" (behavioural sleep problems); "screams in terror and intense fear"; "The child is confused";
        // "The child is difficult to arouse and console" (sleep terrors); "gradually improve spontaneously over months to years and almost always resolve by late childhood" (behavioural sleep problems)
        Line(text: "A night terror looks like this: 2 or 3 hours after she falls asleep she screams, looks terrified and confused, and nothing comforts her. She is still asleep. They stop by themselves as she grows."),
        // "Parents should not wake their child up"; "They should also not try to terminate the episodes, rather should allow them to run their course." (behavioural sleep problems); "may confuse and frighten the child even
        // more"; "A typical episode usually lasts no more than a few minutes, but may be protracted, lasting up to an hour" (sleep terrors)
        Line(text: "Don't wake her or try to stop it: that can frighten her more. Let it pass, mostly in a few minutes, and step in only to keep her from getting hurt. In the morning she won't remember it."),
        // "if their child is in imminent danger, … parents should intervene"; "gently direct their child back to bed"; "keeping the windows locked, … as well as removing sharp objects from the bedroom" (behavioural
        // sleep problems); "sleep deprivation can predispose to sleep terrors" (sleep terrors)
        Line(text: "If she gets up, lead her gently back to bed. Keep her windows locked and sharp things out of her room. Too little sleep can bring one on."),
        // "nightmares generally occur during REM sleep, in the latter half of the sleep period"; "the child often promptly awakes with a clear memory of the event" (behavioural sleep problems)
        Line(text: "A nightmare comes later in the night, and she wakes up and remembers it."),
        // "should also be considered if night terrors occur more than 2 times a week", of a night in a sleep laboratory; "seizures tend to be stereotypic in nature and may occur randomly through the sleep and during the
        // day" (sleep terrors). 911 for a seizure is the Guide's own.
        Line(text: "Call her pediatrician if it happens more than twice a week, or if it looks the same each time and comes at any hour, day or night: that can be a seizure. If her arms and legs jerk in a rhythm, call 911."),
    ], sources: [("Current Pediatric Reviews: sleep terrors", pmc + "PMC8193803/"), ("Singapore Medical Journal: behavioural sleep problems", pmc + "PMC11630493/")])

    /// How much toothpaste is the Guide's own line. The CDC says to ask first about fluoride before she is 2, and the AAP doesn't.
    static let toothbrushing = Question(id: "toothbrushing", title: "What if she won't let me brush her teeth?", topic: "brushing her teeth", months: 12..<72, written: [
        // "they often encountered challenging behavior from children once they reached 18 to 24 mo"; "crying because they did not want their teeth brushed", "keeping their mouths closed", "to want to brush their own teeth" (study:
        // parents and toothbrushing)
        Line(text: "Many parents meet this from about 18 months: she cries, keeps her mouth shut, or wants to do it herself."),
        // "Brush your child’s teeth twice a day with a soft toothbrush." (AAP: 12 months); "Allow your child to choose between 2 good options" (AAP: 15 months)
        Line(text: "Keep to twice a day, with a soft brush. Let her choose between two brushes."),
        // "Help your child brush their teeth until they have good brushing skills." (CDC: children's teeth); "you can go ahead and brush them, and then I’ll check them, and I’ll do them after" (study: mothers who help)
        Line(text: "If she wants to do it herself, let her go first, then brush them yourself. She can't do it well enough alone yet."),
        // "distraction with songs" (study: parents and toothbrushing); "Distract your child with something he likes when he starts to get upset."; "Praise your child when he does what you ask him to do." (AAP: 12 months)
        Line(text: "Sing or give her something she likes to hold, and praise her when she opens her mouth."),
        // "Take your child for a first dental visit as soon as her first tooth erupts or by 12 months of age." (AAP: 12 months); mothers' "need for recommendations from dental care professionals regarding child toothbrushing"
        // (study: mothers who help)
        Line(text: "If you can't get them brushed, have her dentist or pediatrician show you how. If she hasn't seen a dentist yet, it's time: the first visit is by 12 months."),
    ], sources: [
        ("AAP: the 12-month visit", visit + "12-month-visit/"), ("AAP: the 15-month visit", visit + "15-month-visit/"), ("CDC: children's teeth", cdc + "oral-health/prevention/oral-health-tips-for-children.html"),
        ("Study: parents and toothbrushing", pmc + "PMC5576048/"), ("Study: mothers who help", pmc + "PMC11650667/"),
    ])

    /// The AAP's own rule, as a study of daycares gives it, lets a child with a runny nose, a dry cough and no fever in from the start. The CDC's for schools waits until she is getting better: that one is here.
    static let daycareCold = Question(id: "daycare-cold", title: "Can she go to daycare with a cold?", topic: "daycare with a cold", months: 1..<72, written: [
        // "Respiratory virus symptoms are getting better overall for at least 24 hours."; "The child has not had a fever (and is not using fever-reducing medicine) for at least 24 hours."; "should be well enough to
        // participate" (CDC: when a child is sick)
        Line(text: "Yes, once her cold has been getting better for 24 hours, with no fever in that time without fever medicine, and she is well enough to join in."),
        // "can last for as long as 2 weeks" (Canadian Paediatric Society: colds); "clear runny nose for 5 d, dry cough for 3 d, … able to participate in usual activities": "Do NOT exclude" (study: daycares)
        Line(text: "She doesn't have to stay home until her nose stops running. That can take 2 weeks."),
        // "Fever"; "Vomiting more than twice in the preceding 24 hours"; "Diarrhea that causes 'accidents,' is bloody"; "symptoms that are worsening or not improving" (CDC: when a child is sick); "an illness that requires more
        // care than the staff can provide" (Canadian Paediatric Society: daycare)
        Line(text: "Keep her home if she has a fever, vomits, has diarrhea, is getting worse, or needs more care than they can give her there."),
        // "talk to a caregiver about how the child is feeling. Report symptoms of a possible infection, and ask if your child should be excluded" (Canadian Paediatric Society: daycare); "directors would unnecessarily exclude 57% of
        // children" (study: daycares)
        Line(text: "Tell them in the morning how she is, and ask for their own rule. Many are stricter."),
        // The words of the answer on colds.
        Line(text: "Fast breathing, wheezing, or any fever under 3 months: call her pediatrician now. Any other cold under 6 months: call within a day. Trouble breathing, ribs pulling in, or blue or gray lips: call 911.", months: 1..<6),
        Line(text: "Fast breathing or wheezing: call her pediatrician now. An earache, or a fever for over 3 days: call within a day. Trouble breathing, ribs pulling in, or blue or gray lips: call 911.", months: 6..<72),
    ], sources: [
        ("CDC: when a child is sick", cdc + "children-and-school-preparedness/php/interventions/when-students-or-staff-are-sick.html"), ("Canadian Paediatric Society: daycare", pmc + "PMC2819968/"),
        ("Canadian Paediatric Society: colds", pmc + "PMC2722603/"), ("Study: daycares", pmc + "PMC3047469/"),
    ])

    /// No page that could be read says how much water she needs after her first birthday.
    static let drinks = Question(id: "drinks", title: "What can she drink besides milk?", topic: "juice and water", months: 12..<72, written: [
        // "Let your child have cool water when she is thirsty."; "Give your child 16 to 24 oz of milk every day." (AAP: 3 years)
        Line(text: "Water, whenever she is thirsty. Of milk she needs 16 to 24 oz (480 to 720 ml) a day, and no more."),
        // "Know that you don’t need to give your child juice. If you do, don’t give more than 4 oz a day of 100% juice and serve it with meals." (AAP: 18 months)
        Line(text: "She doesn't need juice. If you give it, only 100% juice, with a meal, and no more than 4 oz (120 ml) a day."),
        // "Don’t give your baby soft drinks, tea, coffee, and flavored drinks." (AAP: 9 months); "Choose milk or fortified dairy alternatives that are unflavored and unsweetened. … Your child does not need added sugars." (CDC: milk)
        Line(text: "No soda, tea, coffee or flavored drinks, and no flavored or sweetened milk."),
        // "Use a small plate and cup for eating and drinking."; "If you are still using a bottle, offer only water." (AAP: 12 months); "Wean your child from the bottle."; "Don’t give your child a bottle in bed." (AAP: 15 months)
        Line(text: "Give drinks in a cup. If she still has a bottle, put only water in it, and never give her one in bed.", months: 12..<36),
        // From the Guide's list of when to get help.
        Line(text: "If she pees less than usual, has a dry mouth or cries without tears, call her pediatrician now. With sunken eyes or lethargy, call 911."),
    ], sources: [
        ("AAP: the 18-month visit", visit + "18-month-visit/"), ("AAP: the 3-year visit", visit + "3-year-visit/"), ("AAP: the 12-month visit", visit + "12-month-visit/"), ("AAP: the 15-month visit", visit + "15-month-visit/"),
        ("AAP: the 9-month visit", visit + "9-month-visit/"), ("CDC: milk", cdc + "infant-toddler-nutrition/foods-and-drinks/cows-milk-and-milk-alternatives.html"),
    ])

    // MARK: Pages

    /// The AAP's handout for parents at each visit.
    private static let visit = "https://www.aap.org/en/practice-management/bright-futures/bright-futures-family-centered-care/well-child-visits-parent-and-patient-education/bright-futures-information-for-parents-"
    private static let aap = "https://www.healthychildren.org/English/"
    private static let pmc = "https://pmc.ncbi.nlm.nih.gov/articles/"
    private static let cdc = "https://www.cdc.gov/"
    private static let nichd = "https://safetosleep.nichd.nih.gov/reduce-risk/"
    private static let checker = aap + "tips-tools/symptom-checker/Pages/symptomviewer.aspx?symptom="
    private static let calmingPage = aap + "ages-stages/baby/crying-colic/Pages/Calming-A-Fussy-Baby.aspx"
    private static let colicPage = aap + "ages-stages/baby/crying-colic/Pages/Colic.aspx"
}
