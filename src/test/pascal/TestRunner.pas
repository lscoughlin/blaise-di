program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  di.smoke.tests,
  di.resolver.tests,
  di.binding.tests,
  di.acceptance.tests,
  di.concurrent.tests;

begin
  Halt(RunAll());
end.
