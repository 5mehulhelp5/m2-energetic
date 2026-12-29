<?php

declare(strict_types=1);

namespace Energetic\M2Energetic\Tests\Local\Unit\Cron;

use PHPUnit\Framework\TestCase;

final class SchedulerBinaryWrapperTest extends TestCase
{
    public function testItMapsSupportedLinuxAndMacOsArchitecturesToSchedulerBinaries()
    {
        $wrapperPath = dirname(__DIR__, 4) . '/bin/m2energetic-scheduler';
        $wrapper = file_get_contents($wrapperPath);
        $this->assertTrue(false !== $wrapper, 'Could not read the scheduler wrapper.');

        foreach ([
            "'Linux:x86_64' => 'm2energetic-scheduler-linux-amd64'",
            "'Linux:aarch64' => 'm2energetic-scheduler-linux-arm64'",
            "'Darwin:x86_64' => 'm2energetic-scheduler-darwin-amd64'",
            "'Darwin:arm64' => 'm2energetic-scheduler-darwin-arm64'",
        ] as $platformMapping) {
            $this->assertTrue(
                false !== strpos($wrapper, $platformMapping),
                'Missing scheduler platform mapping: ' . $platformMapping
            );
        }
    }

    public function testItMapsSupportedPlatformsToNativeSchedulerBinaries()
    {
        $wrapperPath = dirname(__DIR__, 4) . '/bin/m2energetic-scheduler';
        $wrapper = file_get_contents($wrapperPath);
        $this->assertTrue(false !== $wrapper, 'Could not read the scheduler wrapper.');

        foreach ([
            "'Linux:x86_64' => 'm2energetic-scheduler-native-linux-amd64'",
            "'Linux:aarch64' => 'm2energetic-scheduler-native-linux-arm64'",
        ] as $platformMapping) {
            $this->assertTrue(
                false !== strpos($wrapper, $platformMapping),
                'Missing native scheduler platform mapping: ' . $platformMapping
            );
        }

        $this->assertTrue(
            false === strpos($wrapper, 'm2energetic-scheduler-native-darwin'),
            'macOS native scheduler binaries are not published'
        );
    }

    public function testItResolvesSelectedBinaryThroughSchedulerConfigProvider()
    {
        $wrapperPath = dirname(__DIR__, 4) . '/bin/m2energetic-scheduler';
        $wrapper = file_get_contents($wrapperPath);
        $this->assertTrue(false !== $wrapper, 'Could not read the scheduler wrapper.');

        $this->assertTrue(
            false !== strpos(
                $wrapper,
                'use Energetic\\M2Energetic\\Provider\\SchedulerConfigProvider;'
            ),
            'The wrapper must import SchedulerConfigProvider.'
        );
        $this->assertTrue(
            false !== strpos($wrapper, 'new SchedulerConfigProvider($directoryList)'),
            'The wrapper must read scheduler_binary through SchedulerConfigProvider.'
        );
        $this->assertTrue(
            false !== strpos($wrapper, '->getSchedulerBinary()'),
            'The wrapper must use SchedulerConfigProvider::getSchedulerBinary().'
        );
        $this->assertTrue(
            false === strpos($wrapper, "'scheduler_binary' !== trim(substr(\$line, 0, \$eqPos))"),
            'The wrapper must not duplicate the scheduler_binary TOML parsing.'
        );
    }
}
