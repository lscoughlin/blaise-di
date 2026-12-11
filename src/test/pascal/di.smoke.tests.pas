unit di.smoke.tests;

interface

uses
  blaise.testing;

type
  TDISmokeTests = class(TTestCase)
  published
    procedure TestPackage;
  end;

implementation

uses
  blaise.di;

procedure TDISmokeTests.TestPackage;
var
  First, Second: TContainerBuilder;
begin
  First := ContainerBuilder();
  Second := ContainerBuilder();
  AssertTrue('builder calls return independent builders', First <> Second);
end;

initialization
  RegisterTest(TDISmokeTests);
end.
