import Foundation

setvbuf(stdout, nil, _IONBF, 0)
exit(SelfContainedTestRunner.runAll())
