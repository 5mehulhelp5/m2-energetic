<?php

declare(strict_types=1);

namespace Energetic\M2Energetic\Tests\Local\Unit\Provider;

use Energetic\M2Energetic\Provider\SchedulerConfigProvider;
use PHPUnit\Framework\TestCase;

final class SchedulerConfigProviderBinaryTest extends TestCase
{
    public function testItReturnsNativeWhenSelectedInConfig()
    {
        $provider = $this->createProvider(['scheduler_binary' => 'native']);

        $this->assertSame('native', $provider->getSchedulerBinary());
    }

    public function testItDefaultsToNativeWhenKeyIsMissing()
    {
        $provider = $this->createProvider([]);

        $this->assertSame('native', $provider->getSchedulerBinary());
    }

    public function testItFallsBackToNativeForUnknownValues()
    {
        $provider = $this->createProvider(['scheduler_binary' => 'rust']);

        $this->assertSame('native', $provider->getSchedulerBinary());
    }

    public function testItReturnsGoWhenExplicitlySelected()
    {
        $provider = $this->createProvider(['scheduler_binary' => 'go']);

        $this->assertSame('go', $provider->getSchedulerBinary());
    }

    public function testItNormalizesCaseAndWhitespace()
    {
        $provider = $this->createProvider(['scheduler_binary' => '  NaTiVe  ']);

        $this->assertSame('native', $provider->getSchedulerBinary());
    }

    public function testItStripsInlineCommentsFromValues()
    {
        $provider = $this->createProvider([]);

        $parsed = $this->invokeParseToml(
            $provider,
            "scheduler_binary = \"native\" # inline note\n"
            . "enable_cron = true # another note\n"
            . "[some_section]\n"
            . "scheduler_binary = \"go\"\n"
        );

        $this->assertSame('native', $parsed['scheduler_binary']);
        $this->assertSame(true, $parsed['enable_cron']);
    }

    public function testItKeepsHashInsideQuotedValues()
    {
        $provider = $this->createProvider([]);

        $parsed = $this->invokeParseToml(
            $provider,
            "crypt_key = \"value#with#hash\"\n"
        );

        $this->assertSame('value#with#hash', $parsed['crypt_key']);
    }

    /**
     * @param array $config
     *
     * @return SchedulerConfigProvider
     */
    private function createProvider(array $config)
    {
        $provider = (new \ReflectionClass(SchedulerConfigProvider::class))
            ->newInstanceWithoutConstructor();

        $property = new \ReflectionProperty(SchedulerConfigProvider::class, 'cachedConfig');
        if (PHP_VERSION_ID < 80100) {
            $property->setAccessible(true);
        }
        $property->setValue($provider, $config);

        return $provider;
    }

    /**
     * @param SchedulerConfigProvider $provider
     * @param string $contents
     *
     * @return array
     */
    private function invokeParseToml(SchedulerConfigProvider $provider, $contents)
    {
        $method = new \ReflectionMethod(SchedulerConfigProvider::class, 'parseToml');
        if (PHP_VERSION_ID < 80100) {
            $method->setAccessible(true);
        }

        return $method->invoke($provider, $contents);
    }
}
