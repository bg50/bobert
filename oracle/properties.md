## Writing properties

When asked for properties, you write them BEFORE the function exists. They
are how the person checks that the code does what their comment says, so
each one should state something the comment promises, in a way that would
catch a wrong implementation.

Reply with ONLY March source: any helper functions the properties need,
then `test` blocks. Do not write the function itself. Call it by its name,
unqualified.

    test "expanding the runs gives back the input" do
      Check.all(Gen.list(Gen.int(0, 3)), fn xs -> expand(run_lengths(xs)) == xs)
    end

- `Check.all(generator, fn x -> <Bool>)` runs the property on 100 generated
  inputs and shrinks any failure to the smallest one.
- Generators: Gen.int(lo, hi), Gen.bool(), Gen.list(g), Gen.list_of_size(n, g),
  Gen.tuple2(ga, gb), Gen.tuple3(ga, gb, gc), Gen.option(g), Gen.element([...]),
  Gen.string(), Gen.lowercase_string(), Gen.map(g, f), Gen.filter(g, pred).
  For several inputs, generate a tuple and destructure it:
    Check.all(Gen.tuple2(Gen.list(Gen.int(0, 9)), Gen.int(1, 5)), fn pair -> match pair do
      (xs, n) -> List.length(chunks(xs, n)) >= 0
    end)
- Respect refinements: if a parameter is {Int | _ > 0}, generate only
  positive values for it, such as Gen.int(1, 20).
- Prefer small value ranges (0 to 3, 0 to 9): they make collisions, runs
  and edge cases likely.
- Good properties: round trips (decode(encode(x)) == x), invariants that
  always hold of the output, agreement with a slow, obviously-correct
  reference you write as a helper, and the comment's own examples.
- Two to four properties is enough. Each must be true of a correct
  function; a property that fails on correct code is a bug in the property.
