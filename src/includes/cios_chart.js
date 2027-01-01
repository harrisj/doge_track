---
layout: false
sitemap: false
---
function sameDay(d1, d2) {
  return d1.getFullYear() === d2.getFullYear() &&
    d1.getMonth() === d2.getMonth() &&
    d1.getDate() === d2.getDate();
}

{% cios = Position.where(title_type: ["cio"]).order_by(:sort_date).all %}
{% positions_by_name = cios.group_by(&:name) %}
var options = {
  series: [
    {% positions_by_name.each do |name, positions| %}
    {
      name: '{{ name }}',
      data: [
        {% positions.each do |pos| %}
        {   
          {% start_date = pos.start_date || pos.sort_date %}
          {% end_date = pos.end_date || Date.today %}
          'x': '{{ pos.agency_id }}',
          'y': [new Date('{{ start_date }}').getTime(), {% if pos.end_date %}new Date('{{ end_date }}').getTime(){% else %}Date.now(){% end %}]
        },
        {% end %}
      ]
    },
    {% end %}
  ],
  chart: {
    height: 450,
    type: 'rangeBar',
    toolbar: {
      show: false
    },
    fontFamily: "Raleway, system-ui, sans-serif",
    background: 'var(--chart-background)',
    foreColor: 'var(--chart-foreground)',
    zoom: {
      enabled: false
    }
  },
  plotOptions: {
    bar: {
      horizontal: true,
      rangeBarGroupRows: true,
      hideZeroBarsWhenGrouped: true
    }
  },
  xaxis: {
    type: 'datetime',
    max: Date.now(),
    min: new Date('2025-01-20').getTime(),
    labels: {
      format: 'MM/yy',
      hideOverlappingLabels: true,
      showDuplicates: false
    }
  },
  title: {
    text: 'DOGE CIOs Across Government',
    style: {
      fontSize: '14px',
      fontWeight: 'bold',
      fontFamily: "Raleway"
    }
  },
  legend: {
    show: false,
  },
              colors: ['#b33f3f', '#b36b3f', '#b3953f', '#7ca34d', '#54a64d', '#4da661', '#4aa6a6', '#4aa68d', '#4a8ba6', '#4a6ba6', '#5c4db3', '#8b4db3', '#a64db3', '#b34db3', '#b34db8', '#b34d7d', '#8a5e4e', '#a67c52', '#52a67c', '#527ca6', '#a6527c', '#8b3d7d', '#7d4e8a', '#5c6b7d'],
  tooltip: {
    theme: 'var(--chart-tooltip-theme)',
      custom: function({series, seriesIndex, dataPointIndex, w}) {
        const value = series[seriesIndex][dataPointIndex]
        const y0 = w.config.series[seriesIndex].data[dataPointIndex].y[0]
        const y1 = w.config.series[seriesIndex].data[dataPointIndex].y[1]
        const fromDate = new Date(y0).toISOString().split('T')[0];
        const toDate = sameDay(new Date(y1), new Date(Date.now())) ? 'today' : new Date(y1).toISOString().split('T')[0];

        const ylabel = w.config.series[seriesIndex].data?.[dataPointIndex]?.x;
        const seriesName = w.config.series[seriesIndex].name ? w.config.series[seriesIndex].name : '';

          return '<div class="gap-1 flex flex-col"><div class="left font-bold">' + seriesName + ' (' + ylabel + ')</div><div class="left">' + fromDate + ' to ' + toDate + "</div></div>"
    }
  }
};

(function() {
  const initChart = () => {
    const container = document.querySelector("#cio-chart");
    if (!container) return;

    // Cleanup any existing instance on this element
    if (container._apexChartInstance && typeof container._apexChartInstance.destroy === 'function') {
      container._apexChartInstance.destroy();
    }

    try {
      container._apexChartInstance = new ApexCharts(container, options);
      container._apexChartInstance.render();
      
      // Trigger resize to ensure dimensions are correct after DOM/layout settled
      window.dispatchEvent(new Event('resize'));
    } catch (e) {
      console.error("ApexCharts initialization failed:", e);
    }
  };

  const pollForElement = () => {
    let attempts = 0;
    const interval = setInterval(() => {
      attempts++;
      if (document.querySelector("#cio-chart") || attempts > 20) {
        clearInterval(interval);
        if (document.querySelector("#cio-chart")) {
          initChart();
        }
      }
    }, 50);
  };

  pollForElement();
})();
